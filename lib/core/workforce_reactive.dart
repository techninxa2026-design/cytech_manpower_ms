import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import 'app_store.dart';
import 'workforce_controller.dart';

/// All role screens observe the same GetX revision in production.
/// Standalone widget tests and the original demo store remain usable
/// without registering a global GetX dependency.
class WorkforceReactive extends StatelessWidget {
  const WorkforceReactive({
    super.key,
    required this.store,
    required this.builder,
  });

  final AppStore store;
  final TransitionBuilder builder;

  @override
  Widget build(BuildContext context) {
    if(Get.isRegistered<WorkforceController>()){
      final controller=Get.find<WorkforceController>();
      if(identical(controller.store,store)){
        return Obx((){
          controller.revision.value;
          return builder(context,null);
        });
      }
    }
    return AnimatedBuilder(animation:store,builder:builder);
  }
}
