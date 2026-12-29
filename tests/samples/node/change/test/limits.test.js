import assert from 'node:assert/strict'
import { describe, test } from 'node:test'
import { accept } from '../src/orders.js'

describe('limits', () => {
  test('ORD-1 rejects an order over the limit', () => {
    assert.equal(accept([{ price: 1001, count: 1 }]), false)
  })
  test('ORD-2 accepts an order at the limit', () => {
    assert.equal(accept([{ price: 1000, count: 1 }]), true)
  })
})
