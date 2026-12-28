# A native Mojo DataFrame and query engine

The first release should read a local CSV with an explicit schema, filter rows, compute a column, group and aggregate, and return a typed DataFrame. Support both eager operations and a lazy query for that workflow. Use Rust Polars as the behavioral reference and design the public API around Mojo's types and ownership conventions. Broader Polars parity is a long-term program across data types, expressions, formats, and execution engines.

## Toolchain and native boundary

- **Mojo 1.3.0** is the latest stable release as of December 28, 2026. Resolve `mojo` from Modular's stable Pixi channel and commit `pixi.lock`. Verify the resolved compiler with `pixi run mojo --version` on each CI platform. Update the lockfile through CI-tested upgrades when a new stable release ships. Start with Apple silicon macOS and x86-64 Linux. [Mojo releases](https://mojolang.org/releases/) · [Stable installation](https://mojolang.org/install/) · [Platform requirements](https://mojolang.org/docs/requirements/)
- **Native implementation.** Write storage, kernels, planning, execution, parsing, and codecs in Mojo. Use the Mojo standard library and its normal compiler/runtime. Rust Polars `0.55.2` can run as a separate development executable to generate and refresh expected results. The package and its ordinary test suite should run using checked-in fixtures without that executable. [Rust Polars crate](https://docs.rs/crate/polars/0.55.2)

## Architecture

| Layer | Initial design |
| --- | --- |
| Storage | Immutable chunks backed by typed contiguous value buffers, an optional validity bitmap, and offsets plus UTF-8 bytes for strings. Keep mutable builders separate. Represent slices with a logical offset and length so views can share buffers once ownership is proven. Allow multiple chunks per column from the start. |
| Frame and schema | A runtime `Schema`, named heterogeneous columns, and checked frame invariants such as equal column lengths. Prototype Mojo 1.3 unions for runtime dtype dispatch and specialize typed kernels at compile time. Dispatch at the chunk boundary to keep the inner loop typed. |
| Compute | Build scalar kernels for slicing, take, filter, arithmetic, reductions, sorting, grouping, and joins. Run the same kernels underneath eager operations and lazy execution. Add SIMD and parallel execution behind those interfaces after measuring the scalar baseline. |
| Query | Use expression and logical-plan nodes with schema resolution before execution. Lower into physical operators, initially in memory. Add an `explain()` view for both the original and optimized logical plans. |
| I/O | Give scans a batch interface and a way to receive projected columns and supported predicates. Start with local files. Implement Arrow IPC and Parquet as later native components against their format specs. |

Arrow's columnar spec gives us a layout reference for bitmaps, offsets, and sliced arrays. Treat Arrow format conformance and zero-copy exchange as explicit later milestones. Mojo's origins and the new union support are worth testing together before committing to the storage API. [Arrow columnar format](https://arrow.apache.org/docs/format/Columnar.html) · [Mojo origins](https://mojolang.org/docs/manual/values/lifetimes/) · [Mojo 1.3 release notes](https://mojolang.org/releases/v1.3.0/)

## Milestones

| Milestone | Deliverable | Exit check |
| --- | --- | --- |
| 0. Toolchain and storage prototype | Stable Pixi environment and a Mojo smoke test. Prototype nullable integer and UTF-8 chunks, heterogeneous columns, and buffer lifetimes. | A mixed-type frame builds on both platforms. Slices across chunk and bitmap boundaries stay valid under the documented owner lifetime. Demonstrate independent ownership before exposing retained slices. |
| 1. In-memory eager engine | `Int64`, `Float64`, `Boolean`, and UTF-8 strings. Construction, `select`, `filter`, `with_columns`, `take`, sort, and single-key grouping with `count`, `sum`, and `mean` for supported types. | A programmatic workload filters and aggregates a mixed-type frame. Rust Polars fixtures match supported schemas, values, and ordering guarantees. |
| 2. First usable release | Explicit-schema CSV ingestion with quoted fields, escaped quotes, embedded newlines, and parse errors. Add `LazyFrame`, `col`, `lit`, the expressions needed by the reference query, `explain`, and `collect`. | The reference workload runs from a local CSV via both APIs and agrees with the golden result. `explain()` shows the scan, filter, computed column, and aggregation. |
| 3. Query breadth and CPU performance | Inner and left joins, composite keys, additional aggregations, expression simplification, and safe projection, predicate, and limit pushdown. Add SIMD and task parallelism where benchmarks justify the change. | Exercise duplicate and null join keys, skew, and output cardinality. Optimized and unoptimized runs agree, and execution metrics show reduced work where pushdown applies. Publish baseline throughput and peak memory. |
| 4. Interchange and bounded-memory execution | Arrow IPC for supported types, then a documented subset of Parquet beginning with local uncompressed primitive reads. Add codecs and encodings incrementally. Stream scan, filter, and projection before tackling partitioned aggregation, joins, sort, and spilling. | Independent Arrow/Parquet readers or writers validate the supported format subset. A chosen streaming workload finishes within its measured memory budget with input larger than that budget. |
| 5. Broader parity | Temporal and nested types, more joins and expressions, windows, and broader format support. Evaluate SQL, cloud I/O, and GPU support as separate projects after the CPU engine matures. | Each feature earns a supported entry in the compatibility matrix with fixtures and a documented API. |

For CSV pushdown, measure skipped value decoding or reduced materialization. The scanner still needs to recognize field and row boundaries. For streaming, document memory behavior operator by operator. A batched scan can use bounded memory while a high-cardinality aggregate still needs substantial state. [Polars lazy optimizations](https://docs.pola.rs/user-guide/lazy/optimizations/) · [Polars streaming](https://docs.pola.rs/user-guide/concepts/streaming/) · [Parquet file format](https://parquet.apache.org/docs/file-format/)

## Compatibility and performance

- Track support by operation, dtype, null behavior, output schema, and ordering. Cover empty and all-null inputs, `NaN`, overflow and casting, null filter masks, duplicate keys, and chunk boundaries. Match defined row order exactly. Where order is unspecified, compare row multisets including duplicate counts. Compare floating-point results with explicit tolerances where evaluation order can affect rounding. [Polars missing data](https://docs.pola.rs/user-guide/expressions/missing-data/) · [Rust Polars join options](https://docs.pola.rs/api/rust/dev/polars/prelude/struct.JoinBuilder.html)
- Use hand-written edge cases alongside small generated fixtures. For lazy rewrites, run execution tests with each rewrite enabled and disabled. Compare output and errors so pushdown preserves casts, null semantics, and the meaning of `limit`.
- Benchmark both in-memory operators and a full CSV query against the pinned Rust reference. Use matched inputs, hardware, thread counts, and build settings. Record wall time, throughput, and peak RSS across row counts, null density, key cardinality, and skew. Set throughput targets after the first baseline.

## First sprint

1. Initialize the workspace on the stable channel and verify the toolchain on macOS and Linux.
2. Use a tiny fixture with `region`, `price`, and `quantity`. Filter `quantity > 0`, compute `revenue = price * quantity`, and sum revenue by region. Include a null price, a null quantity, multiple chunks, and repeated regions. Save the Rust reference output, including its schema.
3. Build the path from buffers to a mixed-type DataFrame and run the fixture in memory using scalar kernels. Prove that slicing, dropping, and sharing release storage correctly. Keep any unsafe pointer handling inside the buffer implementation.
4. Review the prototype before committing to a public API. The main decisions are how buffers are retained, how runtime dtypes dispatch to typed kernels, and how errors are represented. With those settled, extend the same workload through CSV and the lazy planner.
