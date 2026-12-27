import 'package:flutter/material.dart';

import '../core/app_store.dart';
import '../core/cytech_theme.dart';

class LateAttendanceQueue extends StatefulWidget {
  const LateAttendanceQueue({super.key, required this.store});

  final AppStore store;

  @override
  State<LateAttendanceQueue> createState() => _LateAttendanceQueueState();
}

class _LateAttendanceQueueState extends State<LateAttendanceQueue> {
  String? saving;
  bool expanded = false;

  Future<void> decide(LateAttendanceRequest request, bool approve) async {
    if (saving != null) return;
    setState(() => saving = request.id);
    try {
      await widget.store.decideLateAttendance(request.id, approve: approve);
      if (!mounted) return;
      toast(context, approve
          ? '${request.requesterName} can publish once for ${request.workDate}.'
          : 'Request declined. The requester has been notified.');
    } catch (error) {
      if (mounted) toast(context, 'Could not review request. $error');
    } finally {
      if (mounted) setState(() => saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = widget.store.lateAttendanceRequests;
    if (!widget.store.isAdmin || requests.isEmpty) return const SizedBox.shrink();
    return CyCard(
      key: const Key('late_attendance_queue'),
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.schedule_rounded, color: cyOrange, size: 21),
          const SizedBox(width: 8),
          Expanded(child: Text('Late attendance requests (${requests.length})',
              style: const TextStyle(fontWeight: FontWeight.w900, color: cyNavy, fontSize: 16))),
        ]),
        const SizedBox(height: 6),
        const Text('Approval allows one submission for the team and work date shown.',
            style: TextStyle(fontSize: 12, height: 1.4, color: Color(0xFF486176))),
        for (final item in requests.take(expanded ? requests.length : 3)) ...[
          const Divider(height: 26),
          Text(item.requesterName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${item.groupName} · ${item.teamName}', style: const TextStyle(fontSize: 13)),
          Text('Work date  ${item.workDate}',
              style: const TextStyle(color: cyNavy, fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(
              key: ValueKey('late_decline_${item.id}'),
              onPressed: saving == null ? () => decide(item, false) : null,
              child: const Text('Decline'),
            )),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(
              key: ValueKey('late_approve_${item.id}'),
              onPressed: saving == null ? () => decide(item, true) : null,
              child: Text(saving == item.id ? 'Saving…' : 'Approve'),
            )),
          ]),
        ],
        if (requests.length > 3)
          TextButton(
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(expanded ? 'Show fewer' : 'View all requests'),
          ),
      ]),
    );
  }
}
