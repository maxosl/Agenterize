from orders import accept


def test_ord_1_rejects_an_order_over_the_limit():
    assert accept([(1001, 1)]) is False


def test_ord_2_accepts_an_order_at_the_limit():
    assert accept([(1000, 1)]) is True
