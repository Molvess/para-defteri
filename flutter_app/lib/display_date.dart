String displayDate(Object? value) {
  final raw = value?.toString() ?? '';
  DateTime? date = DateTime.tryParse(raw);
  final number = int.tryParse(raw);
  if (date == null && number != null) {
    date = raw.length >= 16
        ? DateTime.fromMicrosecondsSinceEpoch(number)
        : raw.length >= 13
        ? DateTime.fromMillisecondsSinceEpoch(number)
        : DateTime.fromMillisecondsSinceEpoch(number * 1000);
  }
  if (date == null) return raw;
  final local = date.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
}
