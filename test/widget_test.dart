import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grasp_lite/utils/format.dart';

void main() {
  test('Fmt.money \u4fdd\u7559\u4e24\u4f4d\u5c0f\u6570', () {
    expect(Fmt.money(1234.5), '1,234.50');
    expect(Fmt.money(0), '0.00');
  });

  test('Fmt.qty \u7701\u7565\u65e0\u610f\u4e49\u5c0f\u6570', () {
    expect(Fmt.qty(3.0), '3');
    expect(Fmt.qty(2.5), '2.5');
  });

  test('Fmt.toD \u5bb9\u9519', () {
    expect(Fmt.toD(null), 0);
    expect(Fmt.toD('12.5'), 12.5);
    expect(Fmt.toD(7), 7.0);
    expect(Fmt.toD('abc'), 0);
  });

  test('Fmt.dateTime \u7a7a\u503c\u5b89\u5168', () {
    expect(Fmt.dateTime(null), '');
  });
}
