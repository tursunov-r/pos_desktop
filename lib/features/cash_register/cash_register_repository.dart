import '../../core/network/api_client.dart';

/// `/admin/cash-register/*` - same endpoints the web admin's
/// CashRegisterDetail.vue and admin_mobile's CashRegisterRepository use.
class CashRegisterRepository {
  CashRegisterRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<Map<String, dynamic>> myRegisterKey() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/cash-register/mine');
    return response.data!;
  }

  Future<Map<String, dynamic>> getRegister(String ownerType, int ownerId) async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/cash-register/$ownerType/$ownerId');
    return response.data!;
  }

  Future<Map<String, dynamic>> warehouseFinanceReport(int warehouseId, {String period = 'month'}) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/dashboard/warehouse-finance/$warehouseId',
      queryParameters: {'period': period},
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> recount(String ownerType, int ownerId, double newBalance, String? note) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/cash-register/$ownerType/$ownerId/recount',
      data: {'new_balance': newBalance, 'note': note},
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> requestWithdrawal(
    String ownerType,
    int ownerId,
    double amount,
    String category,
    String? comment,
  ) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/cash-register/$ownerType/$ownerId/withdrawals',
      data: {'amount': amount, 'category': category, 'comment': comment},
    );
    return response.data!;
  }
}
