class BookingRefusal implements Exception {
  const BookingRefusal(this.code);

  final String code;

  @override
  String toString() => 'BookingRefusal($code)';
}
