LIMIT = 1000


def total(items):
    return sum(price * count for price, count in items)


def accept(items):
    return total(items) <= LIMIT
