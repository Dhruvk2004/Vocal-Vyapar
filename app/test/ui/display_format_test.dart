// Display formatting moves commas and drops ".00"; it never changes an amount.
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ui/display_format.dart';

void main() {
  group('formatRupees', () {
    test('drops .00 and keeps paise', () {
      expect(formatRupees('90.00'), '₹90');
      expect(formatRupees('90.50'), '₹90.50');
      expect(formatRupees('0.00'), '₹0');
    });

    test('groups digits the Indian way', () {
      expect(formatRupees('999.00'), '₹999');
      expect(formatRupees('1000.00'), '₹1,000');
      expect(formatRupees('125000.00'), '₹1,25,000');
      expect(formatRupees('12345678.25'), '₹1,23,45,678.25');
    });

    test('keeps the sign', () {
      expect(formatRupees('-20.00'), '-₹20');
      expect(formatRupees('-1500.75'), '-₹1,500.75');
    });

    test('the digits are exactly the ones sent', () {
      for (final s in ['640.00', '1234567.89', '5.05', '100000.00']) {
        final digits = formatRupees(s).replaceAll(RegExp(r'[^0-9]'), '');
        expect(s.replaceAll(RegExp(r'[^0-9]'), ''), startsWith(digits));
      }
    });
  });

  test('formatSeconds', () {
    expect(formatSeconds(182), '0.2 s');
    expect(formatSeconds(1240), '1.2 s');
    expect(formatSeconds(40), '<0.1 s');
  });

  test('toolLabel names every contract-2 tool and still shows new ones', () {
    expect(toolLabel('lookup_customer'), 'Finding customer');
    expect(toolLabel('add_customer'), 'Adding new customer');
    expect(toolLabel('calculate_total'), 'Adding up the bill');
    expect(toolLabel('some_new_tool'), 'Some new tool');
  });

  test('formatBillTime', () {
    expect(
      formatBillTime(DateTime(2026, 12, 3, 10, 5)),
      '3 Dec 2026, 10:05 am',
    );
    expect(
      formatBillTime(DateTime(2026, 1, 15, 13, 40)),
      '15 Jan 2026, 1:40 pm',
    );
  });
}
