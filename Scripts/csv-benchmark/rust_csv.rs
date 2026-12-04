use std::ffi::c_void;
use std::slice;

type RowsReceiver = extern "C" fn(
    *mut c_void,
    *const u8,
    usize,
    *const usize,
    usize,
    *const usize,
    usize,
);

#[derive(Default)]
struct Rows {
    bytes: Vec<u8>,
    field_ends: Vec<usize>,
    row_ends: Vec<usize>,
    row_has_content: bool,
}

impl Rows {
    fn finish_field(&mut self) {
        self.field_ends.push(self.bytes.len());
    }

    fn finish_row(&mut self) {
        if self.row_has_content {
            self.finish_field();
            self.row_ends.push(self.field_ends.len());
            self.row_has_content = false;
        }
    }
}

fn parse(input: &[u8]) -> Result<Rows, usize> {
    let mut rows = Rows::default();
    let mut index = 0;
    let mut in_quotes = false;
    let mut line = 1;
    let mut quote_start = 1;

    while index < input.len() {
        let byte = input[index];
        let next = input.get(index + 1).copied();
        match byte {
            b'\r' | b'\n' => {
                let width = if byte == b'\r' && next == Some(b'\n') { 2 } else { 1 };
                line += 1;
                if in_quotes {
                    rows.bytes.extend_from_slice(&input[index..index + width]);
                } else {
                    rows.finish_row();
                }
                index += width;
                continue;
            }
            b'"' if in_quotes && next == Some(b'"') => {
                rows.bytes.push(b'"');
                index += 2;
                continue;
            }
            b'"' => {
                in_quotes = !in_quotes;
                if in_quotes {
                    rows.row_has_content = true;
                    quote_start = line;
                }
            }
            b',' if !in_quotes => {
                rows.row_has_content = true;
                rows.finish_field();
            }
            _ => {
                rows.row_has_content = true;
                rows.bytes.push(byte);
            }
        }
        index += 1;
    }
    if in_quotes {
        return Err(quote_start);
    }
    rows.finish_row();
    Ok(rows)
}

#[no_mangle]
pub unsafe extern "C" fn benchmark_rust_csv(
    input: *const u8,
    length: usize,
    context: *mut c_void,
    receive: RowsReceiver,
) -> usize {
    let input = if length == 0 {
        &[]
    } else {
        // The Swift caller keeps the String's contiguous storage alive
        // through this call. We hold no reference to it after returning.
        unsafe { slice::from_raw_parts(input, length) }
    };
    match parse(input) {
        Ok(rows) => {
            receive(
                context,
                rows.bytes.as_ptr(),
                rows.bytes.len(),
                rows.field_ends.as_ptr(),
                rows.field_ends.len(),
                rows.row_ends.as_ptr(),
                rows.row_ends.len(),
            );
            0
        }
        Err(line) => line,
    }
}
