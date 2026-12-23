String clock12(DateTime time) {
  final hour = time.hour % 12;
  return "${hour == 0 ? 12 : hour}:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}";
}
