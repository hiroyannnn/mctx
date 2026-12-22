///|
fn to_cstr(s : String) -> Bytes {
  @utf8.encode(s) + Bytes::make(1, (0).to_byte())
}

///|
#borrow(path)
extern "C" fn c_path_exists(path : Bytes) -> Int = "mctx_path_exists"

///|
#borrow(path)
extern "C" fn c_is_dir(path : Bytes) -> Int = "mctx_is_dir"

///|
#borrow(path)
extern "C" fn c_is_file(path : Bytes) -> Int = "mctx_is_file"

///|
#borrow(path)
extern "C" fn c_is_dir_nofollow(path : Bytes) -> Int = "mctx_is_dir_nofollow"

///|
#borrow(path)
extern "C" fn c_is_file_nofollow(path : Bytes) -> Int = "mctx_is_file_nofollow"

///|
#borrow(path)
extern "C" fn c_is_symlink(path : Bytes) -> Int = "mctx_is_symlink"

///|
#borrow(path, ok)
extern "C" fn c_read_file(path : Bytes, ok : FixedArray[Int]) -> Bytes = "mctx_read_file"

///|
#borrow(path, data)
extern "C" fn c_write_file(path : Bytes, data : Bytes, len : Int) -> Int = "mctx_write_file"

///|
#borrow(path, data)
extern "C" fn c_write_state_atomic(
  path : Bytes,
  data : Bytes,
  len : Int,
) -> Int = "mctx_write_state_atomic"

///|
#borrow(path)
extern "C" fn c_read_dir_nul(path : Bytes) -> Bytes = "mctx_read_dir_nul"

///|
#borrow(data)
extern "C" fn c_write_stderr(data : Bytes, len : Int) -> Unit = "mctx_write_stderr"

///|
extern "C" fn c_exit(code : Int) -> Unit = "mctx_exit"

///|
pub fn path_exists(path : String) -> Bool {
  c_path_exists(to_cstr(path)) != 0
}

///|
pub fn is_dir(path : String) -> Bool {
  c_is_dir(to_cstr(path)) != 0
}

///|
pub fn is_file(path : String) -> Bool {
  c_is_file(to_cstr(path)) != 0
}

///|
pub fn is_dir_nofollow(path : String) -> Bool {
  c_is_dir_nofollow(to_cstr(path)) != 0
}

///|
pub fn is_file_nofollow(path : String) -> Bool {
  c_is_file_nofollow(to_cstr(path)) != 0
}

///|
pub fn is_symlink(path : String) -> Bool {
  c_is_symlink(to_cstr(path)) != 0
}

///|
pub fn read_file_to_bytes(path : String) -> Bytes? {
  let ok : FixedArray[Int] = [0]
  let data = c_read_file(to_cstr(path), ok)
  if ok[0] != 0 {
    Some(data)
  } else {
    None
  }
}

///|
pub fn decode_utf8_lossy(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes)
}

///|
pub fn read_file_to_string(path : String) -> String? {
  match read_file_to_bytes(path) {
    Some(bytes) => Some(@utf8.decode_lossy(bytes))
    None => None
  }
}

///|
pub fn write_string_to_file(path : String, content : String) -> Bool {
  let data = @utf8.encode(content)
  c_write_file(to_cstr(path), data, data.length()) != 0
}

///|
pub fn write_state_file_atomic(path : String, content : String) -> Bool {
  let data = @utf8.encode(content)
  c_write_state_atomic(to_cstr(path), data, data.length()) != 0
}

///|
pub fn read_dir(path : String) -> Array[String] {
  let raw = c_read_dir_nul(to_cstr(path))
  if raw.length() == 0 {
    return []
  }
  let entries : Array[String] = []
  let mut start = 0
  for i = 0; i < raw.length(); i = i + 1 {
    if raw[i] == (0).to_byte() {
      if i > start {
        let slice_arr : Array[Byte] = []
        for j = start; j < i; j = j + 1 {
          slice_arr.push(raw[j])
        }
        entries.push(@utf8.decode_lossy(Bytes::from_array(slice_arr)))
      }
      start = i + 1
    }
  }
  if start < raw.length() {
    let slice_arr : Array[Byte] = []
    for j = start; j < raw.length(); j = j + 1 {
      slice_arr.push(raw[j])
    }
    entries.push(@utf8.decode_lossy(Bytes::from_array(slice_arr)))
  }
  entries.sort()
  entries
}

///|
pub fn write_stderr(msg : String) -> Unit {
  let data = @utf8.encode(msg)
  c_write_stderr(data, data.length())
}

///|
pub fn exit_process(code : Int) -> Unit {
  c_exit(code)
}
