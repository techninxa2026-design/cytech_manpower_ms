import 'package:flutter/widgets.dart';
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

  @override
  void onInit() {
    super.onInit();
    store.addListener(_syncStore);
    signedIn.value = store.signedIn;
  }

  void _syncStore() {
    if (isClosed) return;
    final changedLogin = signedIn.value != store.signedIn;
    signedIn.value = store.signedIn;
    // Role assignments can change remotely while the app remains open.
    // Avoid showing an old admin page after a permission is removed.
    if (changedLogin || activeTab.value >= visibleTabs) activeTab.value = 0;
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
