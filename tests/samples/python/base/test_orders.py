from orders import total


def test_adds_up_the_items():
    assert total([(2, 3)]) == 6
