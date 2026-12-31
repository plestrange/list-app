const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "27 Dec".
String shortDate(DateTime at) => '${at.day} ${_months[at.month - 1]}';
