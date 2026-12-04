#include <stddef.h>
#include <stdint.h>

// All buffers remain valid only for the duration of the callback.
// Field and row ends are cumulative offsets into the preceding buffer.
typedef void (*CSVRowsReceiver)(void *context,
                                const uint8_t *bytes, size_t byte_count,
                                const size_t *field_ends, size_t field_count,
                                const size_t *row_ends, size_t row_count);

// Returns 0 on success, or the 1-based line of an unterminated quote.
// Swift supplies UTF-8 from an already valid String.
size_t benchmark_rust_csv(const uint8_t *input, size_t length,
                          void *context, CSVRowsReceiver receive);
