from mojo_polars import Column, DataFrame, Int64Chunk, Int64Column, Utf8Column


def sales_fixture() raises -> DataFrame:
    var regions: List[Optional[String]] = [
        String("Nord"),
        String("Sud"),
        String("Nord"),
        String("Sud"),
        String("Québec"),
        String("Nord"),
        String("Québec"),
    ]
    var prices: List[Optional[Int64]] = [
        Int64(10),
        Int64(20),
        None,
        Int64(14),
        Int64(8),
        Int64(7),
        Int64(11),
    ]
    var first_quantities: List[Optional[Int64]] = [Int64(2), Int64(3), Int64(1)]
    var second_quantities: List[Optional[Int64]] = [
        None,
        Int64(0),
        Int64(4),
        Int64(2),
    ]
    var quantities = List[Int64Chunk]()
    quantities.append(Int64Chunk.from_values(first_quantities))
    quantities.append(Int64Chunk.from_values(second_quantities))

    var sales = DataFrame()
    sales.add_column(Column("region", Utf8Column.from_values(regions)))
    sales.add_column(Column("price", Int64Column.from_values(prices)))
    sales.add_column(Column("quantity", Int64Column(quantities^)))
    return sales^


def revenue_by_region(sales: DataFrame) raises -> DataFrame:
    var positive = sales.filter(sales.int64_gt("quantity", 0))
    var revenue = positive.multiply_int64("price", "quantity", "revenue")
    positive.add_column(revenue^)
    return positive.group_sum_int64("region", "revenue", "total_revenue")


def sales_csv(
    summary: DataFrame, *, include_schema: Bool = False
) raises -> String:
    ref region = summary.column("region")
    ref total = summary.column("total_revenue")
    var regions = region.utf8()
    var totals = total.int64()
    var names = summary.column_names()
    var output = String(String(",").join(names), "\n")
    if include_schema:
        output += String(region.dtype(), ",", total.dtype(), "\n")
    for row in range(len(summary)):
        output += String(
            regions.get(row).value(), ",", totals.get(row).value(), "\n"
        )
    return output^
