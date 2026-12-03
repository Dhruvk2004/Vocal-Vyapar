// The owner's approvals against the real Ledger API (contract 4, owner: Dhruv):
// `GET /approvals/{id}` loads the held sale, `POST /approvals/{id}/decision` answers it. Errors keep
// the server's code. Two owner phones may get the same push (R12): when the other one answered
// first (409 `already_decided`), this one reads the approval again and shows that answer.
import '../account/account_api.dart';
import '../api/ledger_http.dart';
import 'approvals.dart';

class HttpApprovals implements Approvals {
  HttpApprovals(this._http);

  final LedgerHttp _http;

  @override
  bool get isSample => false;

  String _path(String id) => '/approvals/${Uri.encodeComponent(id)}';

  @override
  Future<ApprovalDetail> fetch(String id) => _call(
    () async => parsed(await _http.get(_path(id)), ApprovalDetail.fromJson),
  );

  @override
  Future<ApprovalStatus> decide(String id, Decision decision) async {
    try {
      return await _call(() async {
        final answer = await _http.post('${_path(id)}/decision', {
          'decision': decision.name,
        });
        return parsed(answer, (json) => ApprovalStatus.parse(json['status']));
      });
    } on ApprovalException catch (e) {
      if (e.code != 'already_decided') rethrow;
      final status = (await fetch(id)).status;
      if (status == ApprovalStatus.pending) rethrow;
      return status;
    }
  }

  static Future<T> _call<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on AccountApiException catch (e) {
      throw ApprovalException(e.code);
    }
  }
}
