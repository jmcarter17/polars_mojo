# Mojo Polars

An early prototype of a DataFrame library and query engine implemented in Mojo. See the [roadmap](ROADMAP.md) for the planned Polars compatibility work.

## Run the prototype

Use Pixi on Apple silicon macOS or x86-64 Linux. The workspace uses Modular's stable channel and requires Mojo 1.3.0 or newer because it uses native unions. The test and example tasks target the CPU explicitly so they can run without a Metal device.

```sh
pixi install
pixi run mojo --version
pixi run test
pixi run example
```

The example filters a mixed-type sales frame to positive quantities, computes nullable revenue, and sums it by region. The expected output is

```csv
region,total_revenue
Nord,48
Sud,60
Québec,22
```

## Storage prototype

Each column holds immutable chunks. Integer chunks keep contiguous `Int64` values, Boolean chunks pack values into bits, and string chunks keep UTF-8 bytes and offsets. Each chunk can omit its validity bitmap when every row is valid. Slicing retains the original chunk storage and changes the offset and length. Scalar string reads return owned strings.

The frame checks column names, lengths, and dtype access. `DataFrame.filter(mask)` keeps rows with a `True` value in their original order. A one-value Boolean mask applies to every row. Integer comparisons produce nullable Boolean masks, and the sales example passes one into `filter`. The prototype's public API is provisional.

## Cross-check with Rust Polars

The Mojo tests compare the sales result with [the expected columns, types, and rows](tests/fixtures/sales_expected.csv). The Linux CI job checks that fixture against the optional Rust executable, which uses Polars `0.55.2`.

```sh
cargo run --quiet --manifest-path reference/Cargo.toml -- --with-schema
```
