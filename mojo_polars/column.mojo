from std.math import min
from std.memory import ArcPointer


def _check_slice(start: Int, count: Int, size: Int) raises:
    if start < 0 or count < 0 or start > size or count > size - start:
        raise Error("slice out of bounds")


def _check_index(index: Int, size: Int) raises:
    if index < 0 or index >= size:
        raise Error("row index out of bounds")


def _bit_mask(index: Int) -> UInt8:
    return UInt8(1) << UInt8(index % 8)


def _bit_is_set(bitmap: List[UInt8], index: Int) -> Bool:
    return (bitmap[index // 8] & _bit_mask(index)) != 0


def _validity[
    T: Copyable & Deinitable
](values: List[Optional[T]]) -> List[UInt8]:
    # An empty bitmap means every slot is valid.
    var bitmap = List[UInt8]()
    var has_null = False
    for index in range(len(values)):
        if index % 8 == 0:
            bitmap.append(0)
        if values[index] is None:
            has_null = True
        else:
            bitmap[index // 8] |= _bit_mask(index)
    if has_null:
        return bitmap^
    return List[UInt8]()


def _is_valid(bitmap: List[UInt8], index: Int) -> Bool:
    return len(bitmap) == 0 or _bit_is_set(bitmap, index)


trait _Chunk(Copyable, Deinitable, Sized):
    comptime Item: Copyable & Deinitable

    @staticmethod
    def from_values(values: List[Optional[Self.Item]]) -> Self:
        ...

    def get(self, index: Int) raises -> Optional[Self.Item]:
        ...

    def slice(self, start: Int, count: Int) raises -> Self:
        ...


@fieldwise_init
struct _Int64Storage(Movable):
    var values: List[Int64]
    var validity: List[UInt8]


@fieldwise_init
struct Int64Chunk(Movable, _Chunk):
    """A nullable integer chunk that retains its backing storage."""

    comptime Item = Int64

    var _storage: ArcPointer[_Int64Storage]
    var _offset: Int
    var _length: Int

    @staticmethod
    def from_values(values: List[Optional[Int64]]) -> Self:
        var data = List[Int64](capacity=len(values))
        for index in range(len(values)):
            if case .some(value) = values[index]:
                data.append(value)
            else:
                data.append(0)
        var storage = ArcPointer(_Int64Storage(data^, _validity(values)))
        return Self(storage^, 0, len(values))

    def __len__(self) -> Int:
        return self._length

    def get(self, index: Int) raises -> Optional[Int64]:
        _check_index(index, self._length)
        var offset = self._offset + index
        if _is_valid(self._storage[].validity, offset):
            return self._storage[].values[offset]
        return None

    def slice(self, start: Int, count: Int) raises -> Self:
        _check_slice(start, count, self._length)
        return Self(self._storage.copy(), self._offset + start, count)


@fieldwise_init
struct _BooleanStorage(Movable):
    var values: List[UInt8]
    var validity: List[UInt8]


@fieldwise_init
struct BooleanChunk(Movable, _Chunk):
    """A nullable Boolean chunk with separate value and validity bitmaps."""

    comptime Item = Bool

    var _storage: ArcPointer[_BooleanStorage]
    var _offset: Int
    var _length: Int

    @staticmethod
    def from_values(values: List[Optional[Bool]]) -> Self:
        var byte_count = (len(values) + 7) // 8
        var bitmap = List[UInt8](length=byte_count, fill=0)
        for index in range(len(values)):
            if case .some(True) = values[index]:
                bitmap[index // 8] |= _bit_mask(index)
        var storage = ArcPointer(_BooleanStorage(bitmap^, _validity(values)))
        return Self(storage^, 0, len(values))

    def __len__(self) -> Int:
        return self._length

    def get(self, index: Int) raises -> Optional[Bool]:
        _check_index(index, self._length)
        var offset = self._offset + index
        if _is_valid(self._storage[].validity, offset):
            return _bit_is_set(self._storage[].values, offset)
        return None

    def slice(self, start: Int, count: Int) raises -> Self:
        _check_slice(start, count, self._length)
        return Self(self._storage.copy(), self._offset + start, count)


@fieldwise_init
struct _Utf8Storage(Movable):
    var bytes: String
    var offsets: List[Int]
    var validity: List[UInt8]


@fieldwise_init
struct Utf8Chunk(Movable, _Chunk):
    """A nullable UTF-8 chunk with byte offsets into a shared byte buffer."""

    comptime Item = String

    var _storage: ArcPointer[_Utf8Storage]
    var _offset: Int
    var _length: Int

    @staticmethod
    def from_values(values: List[Optional[String]]) -> Self:
        var bytes = String()
        var offsets = List[Int](capacity=len(values) + 1)
        offsets.append(0)
        for index in range(len(values)):
            if case .some(value) = values[index]:
                bytes += value
            offsets.append(bytes.byte_length())
        var storage = ArcPointer(
            _Utf8Storage(bytes^, offsets^, _validity(values))
        )
        return Self(storage^, 0, len(values))

    def __len__(self) -> Int:
        return self._length

    def get(self, index: Int) raises -> Optional[String]:
        _check_index(index, self._length)
        var offset = self._offset + index
        if _is_valid(self._storage[].validity, offset):
            var start = self._storage[].offsets[offset]
            var end = self._storage[].offsets[offset + 1]
            return String(self._storage[].bytes[byte=start:end])
        return None

    def slice(self, start: Int, count: Int) raises -> Self:
        _check_slice(start, count, self._length)
        return Self(self._storage.copy(), self._offset + start, count)


struct ChunkedColumn[Chunk: _Chunk](Copyable, Movable, Sized):
    var _chunks: List[Self.Chunk]
    var _ends: List[Int]

    def __init__(out self, var chunks: List[Self.Chunk]):
        self._chunks = chunks^
        self._ends = List[Int](capacity=len(self._chunks))
        var end = 0
        for index in range(len(self._chunks)):
            end += len(self._chunks[index])
            self._ends.append(end)

    @staticmethod
    def from_values(values: List[Optional[Self.Chunk.Item]]) -> Self:
        var chunks = List[Self.Chunk]()
        if len(values) > 0:
            chunks.append(Self.Chunk.from_values(values))
        return Self(chunks^)

    def __len__(self) -> Int:
        if len(self._ends) == 0:
            return 0
        return self._ends[len(self._ends) - 1]

    def _chunk_start(self, chunk: Int) -> Int:
        if chunk == 0:
            return 0
        return self._ends[chunk - 1]

    def _chunk_at(self, row: Int) -> Int:
        var lower = 0
        var upper = len(self._ends)
        while lower < upper:
            var middle = lower + (upper - lower) // 2
            if row < self._ends[middle]:
                upper = middle
            else:
                lower = middle + 1
        return lower

    def get(self, row: Int) raises -> Optional[Self.Chunk.Item]:
        _check_index(row, len(self))
        var chunk = self._chunk_at(row)
        return self._chunks[chunk].get(row - self._chunk_start(chunk))

    def slice(self, start: Int, count: Int) raises -> Self:
        _check_slice(start, count, len(self))
        var chunks = List[Self.Chunk]()
        var stop = start + count
        var offset = start
        var chunk = self._chunk_at(start)
        while offset < stop:
            var end = min(stop, self._ends[chunk])
            if end > offset:
                chunks.append(
                    self._chunks[chunk].slice(
                        offset - self._chunk_start(chunk), end - offset
                    )
                )
                offset = end
            chunk += 1
        return Self(chunks^)

    def take(self, rows: List[Int]) raises -> Self:
        var values = List[Optional[Self.Chunk.Item]](capacity=len(rows))
        for index in range(len(rows)):
            values.append(self.get(rows[index]))
        return Self.from_values(values)


comptime Int64Column = ChunkedColumn[Int64Chunk]
comptime BooleanColumn = ChunkedColumn[BooleanChunk]
comptime Utf8Column = ChunkedColumn[Utf8Chunk]


union _ColumnData(Copyable):
    case int64(Int64Column)
    case boolean(BooleanColumn)
    case utf8(Utf8Column)


struct Column(Copyable, Movable, Sized):
    var _name: String
    var _data: _ColumnData

    def __init__(out self, var name: String, var data: Int64Column):
        self._name = name^
        self._data = .int64(data^)

    def __init__(out self, var name: String, var data: BooleanColumn):
        self._name = name^
        self._data = .boolean(data^)

    def __init__(out self, var name: String, var data: Utf8Column):
        self._name = name^
        self._data = .utf8(data^)

    def name(self) -> String:
        return self._name.copy()

    def dtype(self) -> String:
        match self._data:
            case .int64(_):
                return "Int64"
            case .boolean(_):
                return "Boolean"
            case .utf8(_):
                return "String"

    def __len__(self) -> Int:
        match self._data:
            case .int64(data):
                return len(data)
            case .boolean(data):
                return len(data)
            case .utf8(data):
                return len(data)

    def int64(self) raises -> Int64Column:
        if case .int64(data) = self._data:
            return data.copy()
        raise Error(String("expected Int64 column: ", self._name))

    def boolean(self) raises -> BooleanColumn:
        if case .boolean(data) = self._data:
            return data.copy()
        raise Error(String("expected Boolean column: ", self._name))

    def utf8(self) raises -> Utf8Column:
        if case .utf8(data) = self._data:
            return data.copy()
        raise Error(String("expected String column: ", self._name))

    def slice(self, start: Int, count: Int) raises -> Self:
        match self._data:
            case .int64(data):
                return Self(self._name.copy(), data.slice(start, count))
            case .boolean(data):
                return Self(self._name.copy(), data.slice(start, count))
            case .utf8(data):
                return Self(self._name.copy(), data.slice(start, count))

    def take(self, rows: List[Int]) raises -> Self:
        match self._data:
            case .int64(data):
                return Self(self._name.copy(), data.take(rows))
            case .boolean(data):
                return Self(self._name.copy(), data.take(rows))
            case .utf8(data):
                return Self(self._name.copy(), data.take(rows))
