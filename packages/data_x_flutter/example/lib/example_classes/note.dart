/// A note stored as a typed box value under an `int` key (no table, no id field).
class const Note({required final String text, required final DateTime createdAt, final bool pinned = false});
