import 'package:get/get.dart';

import 'app_store.dart';
import 'production_app_store.dart';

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
  // Keep the scope tied to identity and navigation permissions, not group
  // membership: creating a group must not throw an Admin back to Home.
  String get _currentNavigationScope {
    if (!store.signedIn) return 'signed-out';
    return '${store.currentUserId}|${store.isAdmin}|${store.hasEngineerRole}|'
        '${store.canViewAvailability}|${store.canViewAppeals}';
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
    // The same tab index maps to different admin and engineer destinations.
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

  int get visibleTabs =>
      (store.isAdmin ? (store is ProductionAppStore ? 9 : 7)
          : (store.hasEngineerRole ? 6 : 5)) +
      (store.canViewAvailability ? 1 : 0) +
      (store.canViewAppeals ? 1 : 0);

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
