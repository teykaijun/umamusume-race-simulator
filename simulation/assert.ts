export function strict(value: unknown, message = 'Upstream assertion failed'): asserts value {
  if (!value) throw new Error(message);
}
