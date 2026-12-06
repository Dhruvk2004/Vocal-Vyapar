// The homes' reads against the real Ledger API (contract 2, owner: Dhruv): `GET /entries/today`,
// `/summary/today`, `/credit`, `/stock` and `/entries/{id}/bill`. The server decides what the
// caller sees from the membership (a helper gets their own entries; the summary, credit and stock
// are owner only). Errors keep the server's code; an answer the app can't read is `bad_response`.
import '../account/account_api.dart';
import '../api/ledger_http.dart';
import 'ledger_reads.dart';

class HttpLedgerReads implements LedgerReads {
  HttpLedgerReads(this._http);

  final LedgerHttp _http;

  @override
  bool get isSample => false;

  @override
  Future<List<LedgerEntry>> todayEntries() => _read(
    '/entries/today',
    (json) => switch (json['entries']) {
      final List<Object?> list => [
        for (final e in list)
          e is Map<String, Object?>
              ? LedgerEntry.fromJson(e)
              : throw const FormatException('Bad entry'),
      ],
      _ => throw const FormatException('Missing entries'),
    },
  );

  @override
  Future<TodaySummary> todaySummary() =>
      _read('/summary/today', TodaySummary.fromJson);

  @override
  Future<CreditList> creditList() => _read('/credit', CreditList.fromJson);

  @override
  Future<List<StockItem>> stockList() => _read(
    '/stock',
    (json) => switch (json['products']) {
      final List<Object?> list => [
        for (final p in list)
          p is Map<String, Object?>
              ? StockItem.fromJson(p)
              : throw const FormatException('Bad product'),
      ],
      _ => throw const FormatException('Missing products'),
    },
  );

  @override
  Future<Bill> bill(String entryId) =>
      _read('/entries/${Uri.encodeComponent(entryId)}/bill', Bill.fromJson);

  @override
  Future<CustomerStatement> statement(String customerId) => _read(
    '/customers/${Uri.encodeComponent(customerId)}/ledger',
    CustomerStatement.fromJson,
  );

  Future<T> _read<T>(
    String path,
    T Function(Map<String, Object?>) parse,
  ) async {
    try {
      return parsed(await _http.get(path), parse);
    } on AccountApiException catch (e) {
      throw LedgerReadException(e.code);
    }
  }
}
