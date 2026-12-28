from std.testing import TestSuite, assert_equal, assert_raises, assert_true

from mojo_polars import (
    BooleanChunk,
    BooleanColumn,
    Column,
    DataFrame,
    Int64Chunk,
    Int64Column,
    Utf8Chunk,
    Utf8Column,
)
from sales_fixture import revenue_by_region, sales_csv, sales_fixture


def _retained_ints() raises -> Int64Column:
    var values = List[Optional[Int64]]()
    for index in range(10):
        if index == 8:
            values.append(None)
        else:
            values.append(Int64(index))

    var tail: List[Optional[Int64]] = [Int64(20), None]
    var chunks = List[Int64Chunk]()
    chunks.append(Int64Chunk.from_values(values))
    chunks.append(Int64Chunk.from_values(List[Optional[Int64]]()))
    chunks.append(Int64Chunk.from_values(tail))
    var original = Int64Column(chunks^)
    return original.slice(7, 5)


def test_retained_slice_across_bitmap_and_chunk_boundaries() raises:
    var retained = _retained_ints()
    assert_equal(len(retained), 5)
    assert_equal(retained.get(0), Optional(Int64(7)))
    assert_true(retained.get(1) is None)
    assert_equal(retained.get(2), Optional(Int64(9)))
    assert_equal(retained.get(3), Optional(Int64(20)))
    assert_true(retained.get(4) is None)
    assert_equal(retained.slice(1, 3).get(2), Optional(Int64(20)))
    assert_equal(len(retained.slice(5, 0)), 0)
    with assert_raises(contains="slice out of bounds"):
        _ = retained.slice(4, 2)
    with assert_raises(contains="row index out of bounds"):
        _ = retained.get(5)


def _retained_strings() raises -> Utf8Chunk:
    var values: List[Optional[String]] = [
        String("abc"),
        String("é🦊"),
        None,
        String(),
    ]
    var original = Utf8Chunk.from_values(values)
    return original.slice(1, 3)


def test_retained_utf8_slice_distinguishes_null_from_empty() raises:
    var retained = _retained_strings()
    assert_equal(retained.get(0), Optional(String("é🦊")))
    assert_true(retained.get(1) is None)
    assert_equal(retained.get(2), Optional(String()))


def _retained_booleans() raises -> BooleanColumn:
    var values: List[Optional[Bool]] = [
        False,
        None,
        True,
        True,
        False,
        False,
        None,
        True,
        False,
        None,
        True,
    ]
    var tail: List[Optional[Bool]] = [True, None, False]
    var chunks = List[BooleanChunk]()
    chunks.append(BooleanChunk.from_values(values))
    chunks.append(BooleanChunk.from_values(tail))
    return BooleanColumn(chunks^).slice(7, 7)


def test_retained_boolean_values_cross_byte_and_chunk_boundaries() raises:
    var retained = _retained_booleans()
    assert_equal(len(retained), 7)
    assert_equal(retained.get(0), Optional(True))
    assert_equal(retained.get(1), Optional(False))
    assert_true(retained.get(2) is None)
    assert_equal(retained.get(3), Optional(True))
    assert_equal(retained.get(4), Optional(True))
    assert_true(retained.get(5) is None)
    assert_equal(retained.get(6), Optional(False))


def test_sales_pipeline() raises:
    var sales = sales_fixture()
    var mask = sales.int64_gt("quantity", 0)
    assert_true(mask.get(3) is None)
    assert_equal(mask.get(4), Optional(False))
    var positive = sales.filter(mask)
    assert_equal(len(positive), 5)
    var revenue = positive.multiply_int64(
        "price", "quantity", "revenue"
    ).int64()
    assert_true(revenue.get(2) is None)
    var result = revenue_by_region(sales)
    assert_equal(result.width(), 2)
    with open("tests/fixtures/sales_expected.csv", "r") as fixture:
        assert_equal(sales_csv(result, include_schema=True), fixture.read())


def test_nullable_mask_filters_mixed_columns_in_row_order() raises:
    var frame = sales_fixture()
    var flags: List[Optional[Bool]] = [
        True,
        False,
        None,
        True,
        False,
        None,
        True,
    ]
    frame.add_column(Column("flag", BooleanColumn.from_values(flags)))

    var first: List[Optional[Bool]] = [None, True]
    var second: List[Optional[Bool]] = [False, True, None, True, False]
    var chunks = List[BooleanChunk]()
    chunks.append(BooleanChunk.from_values(first))
    chunks.append(BooleanChunk.from_values(second))
    var filtered = frame.filter(BooleanColumn(chunks^))

    assert_equal(len(filtered), 3)
    assert_equal(filtered.width(), 4)
    assert_equal(filtered.column("flag").dtype(), String("Boolean"))
    var filtered_flags = filtered.column("flag").slice(0, 3).boolean()
    assert_equal(filtered_flags.get(0), Optional(False))
    assert_equal(filtered_flags.get(1), Optional(True))
    assert_true(filtered_flags.get(2) is None)
    var quantities = filtered.column("quantity").int64()
    assert_equal(quantities.get(0), Optional(Int64(3)))
    assert_true(quantities.get(1) is None)
    assert_equal(quantities.get(2), Optional(Int64(4)))
    assert_equal(len(frame), 7)


def test_mask_broadcast_empty_and_wrong_length() raises:
    var frame = sales_fixture()
    var yes: List[Optional[Bool]] = [True]
    var no: List[Optional[Bool]] = [False]
    var null: List[Optional[Bool]] = [None]
    var empty = List[Optional[Bool]]()
    var wrong: List[Optional[Bool]] = [True, False]

    var all_rows = frame.filter(BooleanColumn.from_values(yes))
    assert_equal(len(all_rows), len(frame))
    assert_equal(all_rows.column("quantity").int64().get(3), Optional[Int64]())

    var no_rows = frame.filter(BooleanColumn.from_values(no))
    assert_equal(len(no_rows), 0)
    assert_equal(no_rows.width(), frame.width())
    assert_equal(no_rows.column("quantity").dtype(), String("Int64"))
    assert_equal(len(frame.filter(BooleanColumn.from_values(null))), 0)
    assert_equal(len(no_rows.filter(BooleanColumn.from_values(yes))), 0)
    assert_equal(len(no_rows.filter(BooleanColumn.from_values(empty))), 0)
    with assert_raises(contains="filter mask length 2"):
        _ = frame.filter(BooleanColumn.from_values(wrong))


def test_null_group_keys_and_all_null_sums() raises:
    var keys: List[Optional[String]] = [None, String(), None, String("x")]
    var values: List[Optional[Int64]] = [None, Int64(4), Int64(3), None]
    var frame = DataFrame()
    frame.add_column(Column("key", Utf8Column.from_values(keys)))
    frame.add_column(Column("value", Int64Column.from_values(values)))
    var result = frame.group_sum_int64("key", "value", "sum")
    var labels = result.column("key").utf8()
    var totals = result.column("sum").int64()
    assert_equal(len(result), 3)
    assert_true(labels.get(0) is None)
    assert_equal(totals.get(0), Optional(Int64(3)))
    assert_equal(labels.get(1), Optional(String()))
    assert_equal(totals.get(1), Optional(Int64(4)))
    assert_equal(labels.get(2), Optional(String("x")))
    assert_equal(totals.get(2), Optional(Int64(0)))


def test_frame_slice_take_and_empty_result() raises:
    var frame = sales_fixture()
    var slice = frame.slice(2, 3)
    var quantities = slice.column("quantity").int64()
    assert_equal(quantities.get(0), Optional(Int64(1)))
    assert_true(quantities.get(1) is None)
    assert_equal(quantities.get(2), Optional(Int64(0)))
    var rows: List[Int] = [6, 0, 6]
    var taken = frame.take(rows)
    var regions = taken.column("region").utf8()
    assert_equal(regions.get(0), Optional(String("Québec")))
    assert_equal(regions.get(1), Optional(String("Nord")))
    assert_equal(regions.get(2), Optional(String("Québec")))
    var empty = frame.filter_int64_gt("quantity", 10)
    assert_equal(len(empty), 0)
    assert_equal(empty.width(), 3)
    assert_equal(empty.column("quantity").dtype(), String("Int64"))
    assert_equal(empty.column("region").dtype(), String("String"))


def test_frame_rejects_bad_columns_and_indices() raises:
    var frame = sales_fixture()
    with assert_raises(contains="unknown column"):
        _ = frame.column("missing")
    with assert_raises(contains="expected Int64 column"):
        _ = frame.filter_int64_gt("region", 0)
    with assert_raises(contains="row index out of bounds"):
        _ = frame.take([-1])
    var duplicate = frame.column("quantity").copy()
    with assert_raises(contains="duplicate column"):
        frame.add_column(duplicate^)
    with assert_raises(contains="column length does not match"):
        var values: List[Optional[Int64]] = [Int64(3)]
        frame.add_column(Column("short", Int64Column.from_values(values)))
    assert_equal(len(frame), 7)
    assert_equal(frame.width(), 3)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
