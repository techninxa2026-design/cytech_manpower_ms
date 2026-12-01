import 'package:get/get.dart';

import 'app_store.dart';

/// GetX view-model for the production shell. All business operations stay in
/// AppStore/ProductionAppStore; the server still authorizes each write.
/// This bridge preserves the approved demo layouts and existing test fixtures.
class WorkforceController extends GetxController {
  WorkforceController(this.store);

  final AppStore store;
  final RxInt revision = 0.obs;
  final RxBool signedIn = false.obs;
  final RxInt activeTab = 0.obs;
  final RxString groupFilter = 'All'.obs;
  final RxString groupSearch = ''.obs;
  String? _navigationScope;

  // The same tab index can mean different screens after a role change.
  // Track the authenticated identity and effective group roles, not just
  // whether the number of visible tabs shrank.
  String get _currentNavigationScope {
    if (!store.signedIn) return 'signed-out';
    final assignedRoles = store.visibleGroups
        .map((group) => '${group.id}:${group.roleOf(store.currentUserId)}')
        .toList()..sort();
    return '${store.currentUserId}|${store.isAdmin}|${store.hasEngineerRole}|'
        '${assignedRoles.join(',')}';
  }

  @override
  void onInit() {
    super.onInit();
    _navigationScope = _currentNavigationScope;
    store.addListener(_syncStore);
    signedIn.value = store.signedIn;
  }

  void _syncStore() {
    if (isClosed) return;
    final currentScope = _currentNavigationScope;
    final changedScope = _navigationScope != currentScope;
    _navigationScope = currentScope;
    signedIn.value = store.signedIn;
    // E.g. Admin tab 5 is Records, but Engineer tab 5 is Approvals.
    // Never preserve that index across a session or permission change.
    if (changedScope) {
      activeTab.value = 0;
      groupFilter.value = 'All';
      groupSearch.value = '';
    } else if (activeTab.value >= visibleTabs) {
      activeTab.value = 0;
    }
    revision.value++;
  }

  int get visibleTabs => store.isAdmin
      ? 7
      : store.hasEngineerRole ? 6 : 5;

  void goToTab(int index) {
    if (index < 0 || index >= visibleTabs) {
      activeTab.value = 0;
      return;
    }
    activeTab.value = index;
  }

  void changeFilter(String value) => groupFilter.value = value;
  void changeSearch(String value) => groupSearch.value = value;

  @override
  void onClose() {
    store.removeListener(_syncStore);
    super.onClose();
  }
}
