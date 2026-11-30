// Shared helpers for the bundle example.
export function greet(name) {
  return "hello, " + name + "!";
}

export function total(xs) {
  let sum = 0;
  for (const x of xs) sum += x;
  return sum;
}
