export const LIMIT = 1000

export function total(items) {
  return items.reduce((sum, item) => sum + item.price * item.count, 0)
}

export function accept(items) {
  return total(items) <= LIMIT
}
