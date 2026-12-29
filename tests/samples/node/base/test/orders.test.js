import assert from 'node:assert/strict'
import { test } from 'node:test'
import { total } from '../src/orders.js'

test('adds up the items', () => {
  assert.equal(total([{ price: 2, count: 3 }]), 6)
})
