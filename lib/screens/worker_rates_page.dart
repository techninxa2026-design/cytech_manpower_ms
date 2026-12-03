import 'package:flutter/material.dart';

import '../core/cytech_theme.dart';
import '../core/production_app_store.dart';

/// Admin-only, rate-only editor backed by the same SQL/API data as the web.
class WorkerRatesPage extends StatefulWidget {
  const WorkerRatesPage({super.key, required this.store});

  final ProductionAppStore store;

  @override
  State<WorkerRatesPage> createState() => _WorkerRatesPageState();
}

class _WorkerRatesPageState extends State<WorkerRatesPage> {
  WorkerRateDirectory? _directory;
  String _search = '';
  String _role = 'all';
  String _status = 'all';
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.store.loadWorkerRates();
      if (!mounted) return;
      setState(() {
        _directory = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  String _message(Object error) => error.toString().replaceFirst(
      RegExp(r'^(Exception: |Bad state: |Invalid argument\(s\): )'), '');

  List<WorkerRateEntry> get _visibleWorkers {
    final query = _search.trim().toLowerCase();
    return (_directory?.workers ?? const <WorkerRateEntry>[]).where((worker) {
      final matchesQuery = query.isEmpty ||
          worker.name.toLowerCase().contains(query) ||
          worker.username.toLowerCase().contains(query) ||
          worker.company.toLowerCase().contains(query);
      final matchesRole = _role == 'all' || worker.role == _role;
      final matchesStatus = _status == 'all' ||
          (_status == 'active' ? worker.isActive : !worker.isActive);
      return matchesQuery && matchesRole && matchesStatus;
    }).toList(growable: false);
  }

  Future<void> _editRate(WorkerRateEntry worker) async {
    final formKey = GlobalKey<FormState>();
    final controller = TextEditingController(
        text: worker.hourlyRate?.toStringAsFixed(2) ?? '');
    var saving = false;
    try {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: cyCanvas,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 8, 20,
                MediaQuery.viewInsetsOf(sheetContext).bottom + 24),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Update hourly rate',
                      style: TextStyle(
                          color: cyNavy,
                          fontSize: 22,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Text(worker.name,
                      style: const TextStyle(
                          color: cyMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('worker_rate_value'),
                    controller: controller,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Hourly rate (BDT)',
                      prefixText: '৳  ',
                      hintText: 'For example, 350.00',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (!RegExp(r'^\d{1,7}(?:\.\d{1,2})?$').hasMatch(text)) {
                        return 'Enter a number with no more than 2 decimals.';
                      }
                      final amount = double.tryParse(text);
                      if (amount == null || amount > 1000000) {
                        return 'Rate must be between 0 and 1,000,000 BDT.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  const InfoBanner(
                    'This changes the rate for future attendance only. Saved rates on existing attendance remain unchanged.',
                    color: cyNavy,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('save_worker_rate_only'),
                    onPressed: saving
                        ? null
                        : () async {
                            if (!(formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            final amount = double.parse(controller.text.trim());
                            setSheetState(() => saving = true);
                            try {
                              await widget.store.updateWorkerRateRemote(
                                  workerId: worker.id, hourlyRate: amount);
                              if (!mounted || !sheetContext.mounted) return;
                              Navigator.of(sheetContext).pop();
                              toast(context, 'Hourly rate saved.');
                              await _load();
                            } catch (error) {
                              if (!sheetContext.mounted) return;
                              toast(sheetContext, 'Rate was not saved: ${_message(error)}');
                            } finally {
                              if (sheetContext.mounted) {
                                setSheetState(() => saving = false);
                              }
                            }
                          },
                    icon: saving
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded),
                    label: Text(saving ? 'SAVING…' : 'SAVE RATE'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.store.isAdmin) {
      return const Center(
          child: EmptyPanel(
              title: 'Administrator access required',
              message: 'Worker rates are available to the Manpower admin only.',
              icon: Icons.lock_outline_rounded));
    }

    final workers = _visibleWorkers;
    final total = _directory?.workers.length ?? 0;
    final configured = _directory?.workers
            .where((worker) => worker.hourlyRate != null)
            .length ??
        0;

    return RefreshIndicator(
      onRefresh: _load,
      color: cyOrange,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(17, 7, 17, 120),
        children: [
          Container(
            padding: const EdgeInsets.all(19),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                  colors: [cyNavy, Color(0xFF18445C)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(21),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.payments_outlined, color: cyOrange, size: 18),
                    SizedBox(width: 8),
                    Text('WORKFORCE / RATE CONTROL',
                        style: TextStyle(
                            color: cyOrange,
                            fontSize: 9,
                            letterSpacing: 1.25,
                            fontWeight: FontWeight.w900)),
                  ]),
                  const SizedBox(height: 11),
                  const Text('Worker rates',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 25,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -.7)),
                  const SizedBox(height: 6),
                  const Text(
                      'Review each member and supervisor’s current hourly rate.',
                      style: TextStyle(
                          color: Color(0xFFB9CDD9),
                          fontSize: 11,
                          height: 1.5)),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                        child: _summaryMetric('PAID WORKERS', total.toString())),
                    const SizedBox(width: 9),
                    Expanded(
                        child: _summaryMetric('RATES SET', '$configured / $total')),
                  ]),
                ]),
          ),
          const SizedBox(height: 13),
          const InfoBanner(
              'Rate updates affect future attendance. Historical attendance and payroll snapshots are preserved.'),
          const SizedBox(height: 13),
          TextField(
            key: const Key('worker_rate_search'),
            onChanged: (value) => setState(() => _search = value),
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search name, username or company'),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 7, runSpacing: 7, children: [
            _filterChip('All roles', _role == 'all', () => setState(() => _role = 'all')),
            _filterChip('Supervisors', _role == 'supervisor',
                () => setState(() => _role = 'supervisor')),
            _filterChip('Members', _role == 'member',
                () => setState(() => _role = 'member')),
          ]),
          const SizedBox(height: 7),
          Wrap(spacing: 7, children: [
            _filterChip('All status', _status == 'all',
                () => setState(() => _status = 'all')),
            _filterChip('Active', _status == 'active',
                () => setState(() => _status = 'active')),
            _filterChip('Inactive', _status == 'inactive',
                () => setState(() => _status = 'inactive')),
          ]),
          const SizedBox(height: 8),
          SectionTitle('Paid workers',
              action: _loading ? 'LOADING' : '${workers.length} SHOWN'),
          if (_loading && _directory == null)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                    child: CircularProgressIndicator(color: cyOrange))),
          if (_error != null && _directory == null)
            CyCard(
              child: Column(children: [
                const Icon(Icons.cloud_off_rounded, color: cyOrange, size: 29),
                const SizedBox(height: 9),
                const Text('Could not load worker rates',
                    style: TextStyle(
                        color: cyNavy, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: cyMuted, fontSize: 11)),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('TRY AGAIN')),
              ]),
            ),
          if (!_loading && _error != null && _directory != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InfoBanner('Refresh failed: $_error',
                    color: const Color(0xFFA46D13),
                    icon: Icons.cloud_off_rounded)),
          if (!_loading && _error == null && workers.isEmpty)
            const EmptyPanel(
                title: 'No workers found',
                message:
                    'Try another search or filter. Members and supervisors appear here.',
                icon: Icons.person_search_rounded),
          for (final worker in workers)
            Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: _workerCard(worker)),
        ],
      ),
    );
  }

  Widget _summaryMetric(String label, String value) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: .08))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 3),
          Text(label,
              style: const TextStyle(
                  color: Color(0xFFB9CDD9),
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .65)),
        ]),
      );

  Widget _filterChip(String label, bool selected, VoidCallback onTap) =>
      FilterChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        labelStyle: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : cyNavy),
        backgroundColor: Colors.white,
        selectedColor: cyNavy,
        side: BorderSide(color: selected ? cyNavy : cyLine),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      );

  Widget _workerCard(WorkerRateEntry worker) => CyCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _avatar(worker.name),
            const SizedBox(width: 11),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(worker.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: cyNavy,
                          fontSize: 13,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(height: 3),
                  if (worker.username.isNotEmpty)
                    Text(worker.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: cyMuted, fontSize: 10)),
                  const SizedBox(height: 4),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.business_outlined,
                        color: cyMuted, size: 13),
                    const SizedBox(width: 4),
                    Expanded(
                        child: Text(worker.company,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: cyMuted, fontSize: 10, height: 1.35))),
                  ]),
                ])),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(
                  worker.hourlyRate == null
                      ? 'NOT SET'
                      : '৳ ${worker.hourlyRate!.toStringAsFixed(2)}',
                  style: const TextStyle(
                      color: cyOrange,
                      fontSize: 13,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              const Text('/ HOUR',
                  style: TextStyle(
                      color: cyMuted,
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .6)),
            ]),
          ]),
          const Divider(height: 22),
          Row(children: [
            StatusPill(worker.role == 'supervisor' ? 'SUPERVISOR' : 'MEMBER',
                tint: cyNavy, background: cyCanvas),
            const SizedBox(width: 7),
            StatusPill(
                worker.isActive ? 'ACTIVE' : 'INACTIVE',
                tint: worker.isActive ? const Color(0xFF16875A) : cyMuted,
                background: worker.isActive
                    ? const Color(0xFFE6F5ED)
                    : const Color(0xFFEEF1F4)),
            const Spacer(),
            TextButton.icon(
                key: Key('edit_worker_rate_${worker.id}'),
                onPressed: () => _editRate(worker),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('EDIT RATE'),
                style: TextButton.styleFrom(
                    foregroundColor: cyOrange,
                    textStyle: const TextStyle(
                        fontSize: 10, fontWeight: FontWeight.w900))),
          ]),
        ]),
      );

  Widget _avatar(String name) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Container(
      width: 43,
      height: 43,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: cyOrangeSoft, borderRadius: BorderRadius.circular(14)),
      child: Text(initials.isEmpty ? '?' : initials,
          style: const TextStyle(
              color: cyOrange, fontSize: 14, fontWeight: FontWeight.w900)),
    );
  }
}
