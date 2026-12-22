#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <dirent.h>
#include <unistd.h>
#endif

#include "moonbit.h"

/* Practical 64 MiB upper bound for safe int32_t allocation in CLI reading */
#define MCTX_MAX_READ_BYTES (64L * 1024L * 1024L)
#define MCTX_MAX_DIR_BYTES  (16L * 1024L * 1024L)

MOONBIT_FFI_EXPORT int mctx_path_exists(moonbit_bytes_t path) {
  struct stat st;
  return stat((const char *)path, &st) == 0 ? 1 : 0;
}

MOONBIT_FFI_EXPORT int mctx_is_dir(moonbit_bytes_t path) {
  struct stat st;
  if (stat((const char *)path, &st) != 0) return 0;
  return S_ISDIR(st.st_mode) ? 1 : 0;
}

MOONBIT_FFI_EXPORT int mctx_is_file(moonbit_bytes_t path) {
  struct stat st;
  if (stat((const char *)path, &st) != 0) return 0;
  return S_ISREG(st.st_mode) ? 1 : 0;
}

/* Non-following stat (lstat) so recursive traversal never follows symlinks */
MOONBIT_FFI_EXPORT int mctx_is_dir_nofollow(moonbit_bytes_t path) {
#ifdef _WIN32
  return mctx_is_dir(path);
#else
  struct stat st;
  if (lstat((const char *)path, &st) != 0) return 0;
  return S_ISDIR(st.st_mode) ? 1 : 0;
#endif
}

MOONBIT_FFI_EXPORT int mctx_is_file_nofollow(moonbit_bytes_t path) {
#ifdef _WIN32
  return mctx_is_file(path);
#else
  struct stat st;
  if (lstat((const char *)path, &st) != 0) return 0;
  return S_ISREG(st.st_mode) ? 1 : 0;
#endif
}

MOONBIT_FFI_EXPORT int mctx_is_symlink(moonbit_bytes_t path) {
#ifdef _WIN32
  (void)path;
  return 0;
#else
  struct stat st;
  if (lstat((const char *)path, &st) != 0) return 0;
  return S_ISLNK(st.st_mode) ? 1 : 0;
#endif
}

MOONBIT_FFI_EXPORT moonbit_bytes_t mctx_read_file(moonbit_bytes_t path, int *out_ok) {
  FILE *f = fopen((const char *)path, "rb");
  if (!f) {
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(f, 0, SEEK_END) != 0) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  long sz = ftell(f);
  if (sz < 0 || sz > MCTX_MAX_READ_BYTES || sz > (long)INT32_MAX) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  if (fseek(f, 0, SEEK_SET) != 0) {
    fclose(f);
    *out_ok = 0;
    return moonbit_make_bytes(0, 0);
  }
  int32_t alloc_len = (int32_t)sz;
  moonbit_bytes_t buf = moonbit_make_bytes(alloc_len, 0);
  if (alloc_len > 0) {
    size_t nread = fread(buf, 1, (size_t)alloc_len, f);
    if (nread != (size_t)alloc_len) {
      fclose(f);
      moonbit_decref(buf);
      *out_ok = 0;
      return moonbit_make_bytes(0, 0);
    }
  }
  fclose(f);
  *out_ok = 1;
  return buf;
}

MOONBIT_FFI_EXPORT int mctx_write_file(moonbit_bytes_t path, moonbit_bytes_t data, int len) {
  if (len < 0) return 0;
  FILE *f = fopen((const char *)path, "wb");
  if (!f) return 0;
  if (len > 0) {
    size_t nwritten = fwrite(data, 1, (size_t)len, f);
    if (nwritten != (size_t)len) {
      fclose(f);
      return 0;
    }
  }
  if (fclose(f) != 0) return 0;
  return 1;
}

/* Safe atomic state-file write: refuses symlinks, creates temp file with 0600, then renames */
MOONBIT_FFI_EXPORT int mctx_write_state_atomic(moonbit_bytes_t path, moonbit_bytes_t data, int len) {
  if (len < 0) return 0;
#ifdef _WIN32
  return mctx_write_file(path, data, len);
#else
  const char *target = (const char *)path;
  struct stat st;
  if (lstat(target, &st) == 0) {
    if (S_ISLNK(st.st_mode) || !S_ISREG(st.st_mode)) {
      return 0;
    }
  }
  size_t tlen = strlen(target);
  char *tmp = (char *)malloc(tlen + 32);
  if (!tmp) return 0;
  snprintf(tmp, tlen + 32, "%s.tmp.%ld", target, (long)getpid());

  int fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (fd < 0) {
    free(tmp);
    return 0;
  }
  int ok = 1;
  size_t off = 0;
  while (off < (size_t)len) {
    ssize_t w = write(fd, ((const char *)data) + off, (size_t)len - off);
    if (w <= 0) {
      ok = 0;
      break;
    }
    off += (size_t)w;
  }
  if (close(fd) != 0) ok = 0;
  if (!ok || rename(tmp, target) != 0) {
    unlink(tmp);
    free(tmp);
    return 0;
  }
  free(tmp);
  return 1;
#endif
}

/* Returns all directory entries (excluding "." and "..") separated by NUL ('\0') bytes */
MOONBIT_FFI_EXPORT moonbit_bytes_t mctx_read_dir_nul(moonbit_bytes_t path) {
#ifdef _WIN32
  (void)path;
  return moonbit_make_bytes(0, 0);
#else
  DIR *d = opendir((const char *)path);
  if (!d) return moonbit_make_bytes(0, 0);

  size_t cap = 4096;
  size_t len = 0;
  char *acc = (char *)malloc(cap);
  if (!acc) {
    closedir(d);
    return moonbit_make_bytes(0, 0);
  }

  struct dirent *ent;
  while ((ent = readdir(d)) != NULL) {
    const char *name = ent->d_name;
    if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) continue;
    size_t nlen = strlen(name);
    if (nlen == 0) continue;
    size_t need = len + nlen + (len > 0 ? 1 : 0);
    if (need > (size_t)MCTX_MAX_DIR_BYTES || need > (size_t)INT32_MAX) {
      break;
    }
    if (need + 1 > cap) {
      size_t new_cap = cap * 2;
      if (new_cap < need + 1) new_cap = need + 1;
      if (new_cap > (size_t)MCTX_MAX_DIR_BYTES + 1) new_cap = (size_t)MCTX_MAX_DIR_BYTES + 1;
      char *next = (char *)realloc(acc, new_cap);
      if (!next) {
        free(acc);
        closedir(d);
        return moonbit_make_bytes(0, 0);
      }
      acc = next;
      cap = new_cap;
    }
    if (len > 0) {
      acc[len++] = '\0';
    }
    memcpy(acc + len, name, nlen);
    len += nlen;
  }
  closedir(d);

  int32_t out_len = (int32_t)len;
  moonbit_bytes_t out = moonbit_make_bytes(out_len, 0);
  if (out_len > 0) memcpy(out, acc, (size_t)out_len);
  free(acc);
  return out;
#endif
}

MOONBIT_FFI_EXPORT void mctx_write_stderr(moonbit_bytes_t data, int len) {
  if (len > 0) {
    size_t _ignored = fwrite(data, 1, (size_t)len, stderr);
    (void)_ignored;
    fflush(stderr);
  }
}

MOONBIT_FFI_EXPORT void mctx_exit(int code) {
  exit(code);
}
