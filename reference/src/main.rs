use polars::{df, prelude::*};

fn main() -> PolarsResult<()> {
    let sales = df![
        "region" => ["Nord", "Sud", "Nord", "Sud", "Québec", "Nord", "Québec"],
        "price" => [Some(10_i64), Some(20), None, Some(14), Some(8), Some(7), Some(11)],
        "quantity" => [Some(2_i64), Some(3), Some(1), None, Some(0), Some(4), Some(2)],
    ]?;

    let result = sales
        .lazy()
        .filter(col("quantity").gt(lit(0_i64)))
        .with_column((col("price") * col("quantity")).alias("revenue"))
        .group_by_stable([col("region")])
        .agg([col("revenue").sum().alias("total_revenue")])
        .collect()?;

    let regions = result.column("region")?.str()?;
    let totals = result.column("total_revenue")?.i64()?;
    let names = result.get_column_names();
    let header = names.iter().map(|name| name.as_str()).collect::<Vec<_>>();
    println!("{}", header.join(","));
    if std::env::args().any(|arg| arg == "--with-schema") {
        println!("String,Int64");
    }
    for (region, total) in regions.into_iter().zip(totals) {
        if let (Some(region), Some(total)) = (region, total) {
            println!("{region},{total}");
        } else {
            return Err(PolarsError::ComputeError("unexpected null in sales result".into()));
        }
    }
    Ok(())
}
