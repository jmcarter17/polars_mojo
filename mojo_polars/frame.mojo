from .column import BooleanColumn, Column, Int64Column, Utf8Column, _check_slice


struct DataFrame(Copyable, Movable, Sized):
    """A named collection of columns with the same number of rows."""

    var _columns: List[Column]
    var _height: Int

    def __init__(out self):
        self._columns = List[Column]()
        self._height = 0

    def __len__(self) -> Int:
        return self._height

    def width(self) -> Int:
        return len(self._columns)

    def column_names(self) -> List[String]:
        var names = List[String](capacity=len(self._columns))
        for index in range(len(self._columns)):
            names.append(self._columns[index].name())
        return names^

    def column(self, name: String) raises -> ref[self._columns[0]] Column:
        for index in range(len(self._columns)):
            if self._columns[index].name() == name:
                return self._columns[index]
        raise Error(String("unknown column: ", name))

    def add_column(mut self, var column: Column) raises:
        if len(self._columns) == 0:
            self._height = len(column)
        elif len(column) != self._height:
            raise Error("column length does not match DataFrame height")

        var name = column.name()
        for index in range(len(self._columns)):
            if self._columns[index].name() == name:
                raise Error(String("duplicate column: ", name))
        self._columns.append(column^)

    def slice(self, start: Int, count: Int) raises -> Self:
        _check_slice(start, count, self._height)
        var result = Self()
        for index in range(len(self._columns)):
            result.add_column(self._columns[index].slice(start, count))
        return result^

    def take(self, rows: List[Int]) raises -> Self:
        var result = Self()
        if len(self._columns) == 0 and len(rows) != 0:
            raise Error("row index out of bounds")
        for index in range(len(self._columns)):
            result.add_column(self._columns[index].take(rows))
        return result^

    def filter(self, mask: BooleanColumn) raises -> Self:
        """Keep rows with a true mask value, preserving their original order."""
        if len(mask) == 1:
            if mask.get(0).or_else(False):
                return self.copy()
            return self.slice(0, 0)
        if len(mask) != self._height:
            raise Error(
                String(
                    "filter mask length ",
                    len(mask),
                    " does not match DataFrame height ",
                    self._height,
                )
            )

        var keep = List[Int]()
        for row in range(self._height):
            if mask.get(row).or_else(False):
                keep.append(row)
        return self.take(keep)

    def int64_gt(self, name: String, threshold: Int64) raises -> BooleanColumn:
        """Compare an integer column with a scalar, preserving nulls."""
        var values = self.column(name).int64()
        var mask = List[Optional[Bool]](capacity=self._height)
        for row in range(self._height):
            if case .some(value) = values.get(row):
                mask.append(value > threshold)
            else:
                mask.append(None)
        return BooleanColumn.from_values(mask)

    def filter_int64_gt(self, name: String, threshold: Int64) raises -> Self:
        return self.filter(self.int64_gt(name, threshold))

    def multiply_int64(
        self, left: String, right: String, var output: String
    ) raises -> Column:
        var lhs = self.column(left).int64()
        var rhs = self.column(right).int64()
        var products = List[Optional[Int64]](capacity=self._height)
        for row in range(self._height):
            var a = lhs.get(row)
            var b = rhs.get(row)
            if a is None or b is None:
                products.append(None)
            else:
                products.append(a.value() * b.value())
        return Column(output^, Int64Column.from_values(products))

    def group_sum_int64(
        self, key: String, value: String, var output: String
    ) raises -> Self:
        """Group by UTF-8 keys in first-seen order and sum non-null integers."""
        if key == output:
            raise Error(String("duplicate column: ", key))

        var keys = self.column(key).utf8()
        var values = self.column(value).int64()
        var groups = Dict[String, Int]()
        var null_group = Optional[Int]()
        var labels = List[Optional[String]]()
        var totals = List[Int64]()

        for row in range(self._height):
            var label = keys.get(row)
            var group: Int
            if label is None:
                if null_group is None:
                    null_group = len(totals)
                    labels.append(None)
                    totals.append(0)
                group = null_group.value()
            else:
                ref text = label.value()
                group = groups.get(text, len(totals))
                if group == len(totals):
                    groups[text.copy()] = group
                    labels.append(text.copy())
                    totals.append(0)
            totals[group] += values.get(row).or_else(0)

        var sums = List[Optional[Int64]](capacity=len(totals))
        for total in totals:
            sums.append(total)

        var result = Self()
        result.add_column(Column(key.copy(), Utf8Column.from_values(labels)))
        result.add_column(Column(output^, Int64Column.from_values(sums)))
        return result^
