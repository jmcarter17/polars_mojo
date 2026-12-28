from sales_fixture import revenue_by_region, sales_csv, sales_fixture


def main() raises:
    var summary = revenue_by_region(sales_fixture())
    print(sales_csv(summary), end="")
