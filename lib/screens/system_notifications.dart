import 'package:flutter/material.dart';

import '../core/app_store.dart';
import '../core/cytech_theme.dart';
import '../core/production_app_store.dart';

import 'group_room.dart';
import 'appeals_center.dart';
import 'engineer_approvals.dart';
import 'public_notices.dart';
import 'attendance_records.dart';
import 'users_center.dart';
import 'inventory_center.dart';
import 'worker_rates_page.dart';

class SystemNotificationsCenter extends StatefulWidget {
  const SystemNotificationsCenter({super.key, required this.store,
    this.initialNotificationId});
  final AppStore store;
  final String? initialNotificationId;

  @override
  State<SystemNotificationsCenter> createState() =>
      _SystemNotificationsCenterState();
}

class _SystemNotificationsCenterState extends State<SystemNotificationsCenter> {
  bool _unreadOnly = false;
  @override void initState(){
    super.initState();
    if(widget.initialNotificationId!=null){
      WidgetsBinding.instance.addPostFrameCallback((_)async{
        if(!mounted)return;
        if(widget.store is ProductionAppStore){
          try{await (widget.store as ProductionAppStore).refresh();}
          catch(_){/* Show the inbox even if a background refresh fails. */}
        }
        if(!mounted)return;
        final match=widget.store.notifications.where((n)=>
          n.id==widget.initialNotificationId).firstOrNull;
        if(match!=null)await _openNotification(match);
      });
    }
  }
  bool _busy = false;

  Future<void> _markRead(SystemNotification item) async {
    if (item.isRead || widget.store is! ProductionAppStore) return;
    try {
      await (widget.store as ProductionAppStore)
          .markSystemNotificationReadRemote(item.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update this notification: $error')),
        );
      }
    }
  }

  Future<void> _openNotification(SystemNotification item)async{
    await _markRead(item);
    if(!mounted)return;
    final store=widget.store;
    final title=item.title.toLowerCase();
    Widget? destination;
    if(title.contains('appeal'))destination=AppealsCenter(store:store);
    else if(title.contains('work notice'))
      destination=WorkNoticeCenter(store:store);
    else if(title.contains('attendance review')&&!store.isAdmin)
      destination=EngineerApprovalsCenter(store:store);
    else if((title.contains('user registration')||title.contains('account'))&&store.isAdmin)
      destination=UsersCenter(store:store);
    else if((title.contains('worker rate')||title.contains('hourly rate'))&&
      store is ProductionAppStore&&store.isAdmin)
      destination=WorkerRatesPage(store:store);
    else if((title.contains('inventory')||title.contains('stock'))&&
      store is ProductionAppStore&&store.isAdmin)
      destination=InventoryCenter(store:store);
    else if(item.groupId!=null&&store.groups.any((g)=>g.id==item.groupId)){
      final group=store.group(item.groupId!);
      if(item.teamId!=null&&group.teamAssignments.isNotEmpty&&
        !store.canEnterTeam(group,item.teamId)){
        toast(context,'This Team is no longer assigned to your account.');return;
      }
      final tab=item.workEventId!=null||title.contains('work event')?5:
        title.contains('issue')||title.contains('complaint')?2:
        title.contains('attendance')?1:
        title.contains('team notice')||title.contains('notice')?4:0;
      destination=GroupRoom(store:store,groupId:item.groupId!,
        teamId:item.teamId,initialTab:tab==4&&item.teamId==null?1:tab);
    }else if(title.contains('work notice')||title.contains('public notice')||
      title.contains('schedule'))destination=WorkNoticeCenter(store:store);
    else if(title.contains('attendance')&&store.isAdmin)
      destination=AttendanceRecordsCenter(store:store);
    if(destination!=null){
      await Navigator.push(context,MaterialPageRoute(builder:(_)=>destination!));
    }else{
      await showDialog<void>(context:context,builder:(context)=>AlertDialog(
        title:Text(item.title),content:Text(item.message),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),
          child:const Text('CLOSE'))]));
    }
  }

  Future<void> _markAllRead() async {
    if (widget.store is! ProductionAppStore || _busy) return;
    setState(() => _busy = true);
    try {
      await (widget.store as ProductionAppStore)
          .markAllSystemNotificationsReadRemote();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update notifications: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    if (widget.store is! ProductionAppStore || _busy) return;
    setState(() => _busy = true);
    try {
      await (widget.store as ProductionAppStore).refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Notifications could not refresh: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) {
          final items = widget.store.notifications
              .where((item) => !_unreadOnly || !item.isRead)
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(17, 12, 17, 28),
            children: [
              _summaryCard(),
              if (widget.store is ProductionAppStore && widget.store.isAdmin) ...[
                const SizedBox(height: 12),
                _sendUpdateCard(context),
              ],
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                  child: Text('Your inbox', style: Theme.of(context).textTheme.titleLarge),
                ),
                IconButton(
                  tooltip: 'Refresh notifications',
                  onPressed: _busy ? null : _refresh,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 19,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ]),
              const SizedBox(height: 7),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: !_unreadOnly,
                  onSelected: (_) => setState(() => _unreadOnly = false),
                  selectedColor: cyOrangeSoft,
                ),
                ChoiceChip(
                  label: Text('Unread ${widget.store.unreadNotificationCount}'),
                  selected: _unreadOnly,
                  onSelected: (_) => setState(() => _unreadOnly = true),
                  selectedColor: cyOrangeSoft,
                ),
                if (widget.store.unreadNotificationCount > 0)
                  TextButton.icon(
                    onPressed: _busy ? null : _markAllRead,
                    icon: const Icon(Icons.done_all_rounded, size: 17),
                    label: const Text('Mark all read'),
                  ),
              ]),
              const SizedBox(height: 10),
              if (items.isEmpty)
                _emptyState()
              else
                for (final item in items) ...[
                  _notificationCard(item),
                  const SizedBox(height: 10),
                ],
              if (widget.store is ProductionAppStore && widget.store.isAdmin) ...[
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(child: Text('Updates you sent',
                    style: Theme.of(context).textTheme.titleLarge)),
                  Text('${widget.store.sentNotifications.length}',
                    style: const TextStyle(color: cyMuted,fontSize: 11,
                      fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 9),
                if (widget.store.sentNotifications.isEmpty)
                  _emptySentState()
                else
                  for (final item in widget.store.sentNotifications) ...[
                    _sentNotificationCard(item),
                    const SizedBox(height: 10),
                  ],
              ],
            ],
          );
        },
      );

  Widget _summaryCard() => Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(19),
          gradient: const LinearGradient(
            colors: [cyNavy, cyNavyLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x1B071A2E), blurRadius: 18, offset: Offset(0, 8)),
          ],
        ),
        child: Row(children: [
          Container(
            width: 47,
            height: 47,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(Icons.notifications_active_rounded, color: Colors.white),
          ),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ROLE-BASED SYSTEM ACTIVITY', style: TextStyle(
              color: Color(0xFFFF9B71), fontSize: 9, letterSpacing: 1.4,
              fontWeight: FontWeight.w900,
            )),
            const SizedBox(height: 5),
            Text(
              widget.store.unreadNotificationCount == 0
                  ? 'You’re all caught up'
                  : '${widget.store.unreadNotificationCount} updates to review',
              style: const TextStyle(color: Colors.white, fontSize: 17,
                fontWeight: FontWeight.w900),
            ),
          ])),
          if (widget.store.unreadNotificationCount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: cyOrange,
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                widget.store.unreadNotificationCount > 99
                    ? '99+'
                    : '${widget.store.unreadNotificationCount}',
                style: const TextStyle(color: Colors.white,
                  fontSize: 11, fontWeight: FontWeight.w900),
              ),
            ),
        ]),
      );

  Widget _sendUpdateCard(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => NotificationComposerPage(store: widget.store),
          )),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E9EE)),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: cyOrangeSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.campaign_rounded, color: cyOrange),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Send a system update', style: TextStyle(
                    color: cyNavy, fontSize: 14, fontWeight: FontWeight.w900)),
                  SizedBox(height: 4),
                  Text('Notify all workers or choose an audience', style: TextStyle(
                    color: cyMuted, fontSize: 11, height: 1.4)),
                ],
              )),
              const Icon(Icons.arrow_forward_rounded, color: cyOrange),
            ]),
          ),
        ),
      );

  Widget _emptyState() => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: const Color(0xFFE2E9EE)),
        ),
        child: const Column(children: [
          Icon(Icons.notifications_none_rounded, color: cyMuted, size: 34),
          SizedBox(height: 9),
          Text('No notifications here', style: TextStyle(
            color: cyNavy, fontWeight: FontWeight.w900, fontSize: 15)),
          SizedBox(height: 5),
          Text('Account approvals, assignments, work notices, attendance, issues and role-relevant operations updates will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: cyMuted, fontSize: 12, height: 1.5)),
        ]),
      );

  Widget _emptySentState() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E9EE)),
        ),
        child: const Column(children: [
          Icon(Icons.campaign_outlined, color: cyMuted, size: 28),
          SizedBox(height: 7),
          Text('No announcements sent yet', style: TextStyle(color: cyNavy,
            fontWeight: FontWeight.w900, fontSize: 13)),
          SizedBox(height: 4),
          Text('Announcements you send will show recipient and read totals here.',
            textAlign: TextAlign.center, style: TextStyle(color: cyMuted,
              fontSize: 11, height: 1.45)),
        ]),
      );

  Widget _sentNotificationCard(SentSystemNotification item) {
    final audience = item.audienceType == 'group'
        ? item.groupName ?? 'One group'
        : item.audienceType == 'people' ? 'Selected people' : 'Everyone';
    final accent = item.priority == 'urgent'
        ? const Color(0xFFCB3A2C)
        : item.priority == 'important' ? const Color(0xFFB27415) : cyOrange;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E9EE)),
        boxShadow: const [BoxShadow(color: Color(0x0D071A2E),
          blurRadius: 13, offset: Offset(0, 5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 6, runSpacing: 5, children: [
          _tag(item.category.toUpperCase(), const Color(0xFFEDF3F7),
            const Color(0xFF536B7E)),
          _tag(item.priority.toUpperCase(), accent.withValues(alpha: .11), accent),
          _tag(audience, const Color(0xFFF2F4F6), const Color(0xFF536B7E)),
        ]),
        const SizedBox(height: 8),
        Text(item.title, style: const TextStyle(color: cyNavy, fontSize: 14,
          fontWeight: FontWeight.w900, height: 1.3)),
        const SizedBox(height: 5),
        Text(item.message, style: const TextStyle(color: Color(0xFF51697C),
          fontSize: 12, height: 1.5)),
        const SizedBox(height: 11),
        Wrap(spacing: 8, runSpacing: 6, children: [
          _deliveryCount('${item.recipientCount} recipients'),
          _deliveryCount('${item.readCount} read'),
          _deliveryCount('${item.unreadCount} unread'),
        ]),
        const SizedBox(height: 7),
        Text('${item.createdByName} · ${_date(item.createdAt)}',
          style: const TextStyle(color: cyMuted, fontSize: 10)),
      ]),
    );
  }

  Widget _deliveryCount(String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(color: const Color(0xFFF2F5F7),
          borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: const TextStyle(color: Color(0xFF536B7E),
          fontSize: 10, fontWeight: FontWeight.w800)),
      );

  Widget _notificationCard(SystemNotification item) {
    final accent = item.priority == 'urgent'
        ? const Color(0xFFCB3A2C)
        : item.priority == 'important'
            ? const Color(0xFFB27415)
            : cyOrange;
    return InkWell(
      key:ValueKey('open_notification_${item.id}'),
      onTap:()=>_openNotification(item),
      borderRadius:BorderRadius.circular(16),
      child:Container(
      decoration: BoxDecoration(
        color: item.isRead ? Colors.white : const Color(0xFFFFFCFA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: item.isRead ? const Color(0xFFE2E9EE) : const Color(0xFFF4C7B6)),
        boxShadow: const [BoxShadow(color: Color(0x0D071A2E), blurRadius: 13, offset: Offset(0, 5))],
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 39,
              height: 39,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_categoryIcon(item.category), color: accent, size: 20),
            ),
            const SizedBox(width: 11),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _tag(item.category.toUpperCase(), const Color(0xFFEDF3F7), const Color(0xFF536B7E)),
                  _tag(item.priority.toUpperCase(), accent.withValues(alpha: .11), accent),
                  if (item.groupName?.isNotEmpty == true)
                    _tag(item.groupName!, const Color(0xFFF2F4F6), const Color(0xFF536B7E)),
                ]),
              const SizedBox(height: 7),
              Text(item.title, style: const TextStyle(
                color: cyNavy, fontSize: 15, fontWeight: FontWeight.w900, height: 1.3)),
            ])),
            if (!item.isRead)
              Container(width: 8, height: 8, margin: const EdgeInsets.only(top: 5),
                decoration: const BoxDecoration(color: cyOrange, shape: BoxShape.circle)),
          ]),
          const SizedBox(height: 11),
          Text(item.message, style: const TextStyle(
            color: Color(0xFF51697C), fontSize: 12, height: 1.6)),
          const SizedBox(height: 11),
          Row(children: [
            const Icon(Icons.person_outline_rounded, size: 14, color: cyMuted),
            const SizedBox(width: 4),
            Expanded(child: Text('${item.createdByName} · ${_date(item.createdAt)}',
              style: const TextStyle(color: cyMuted, fontSize: 10),
              maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (!item.isRead)
              TextButton(
                onPressed: () => _markRead(item),
                style: TextButton.styleFrom(foregroundColor: cyOrange,
                  visualDensity: VisualDensity.compact),
                child: const Text('Mark read', style: TextStyle(fontSize: 11,
                  fontWeight: FontWeight.w800)),
              )
            else
              const Text('Read', style: TextStyle(color: Color(0xFF688473),
                fontSize: 10, fontWeight: FontWeight.w800)),
          ]),
        ]),
      ),
    ));
  }

  Widget _tag(String label, Color background, Color foreground) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: TextStyle(color: foreground, fontSize: 8,
          fontWeight: FontWeight.w900, letterSpacing: .3)),
      );

  IconData _categoryIcon(String category) => switch (category) {
        'safety' => Icons.health_and_safety_outlined,
        'maintenance' => Icons.build_outlined,
        'operations' => Icons.precision_manufacturing_outlined,
        _ => Icons.info_outline_rounded,
      };

  String _date(String value) {
    final parsed = DateTime.tryParse(value)?.toLocal();
    if (parsed == null) return value;
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final hour = parsed.hour.toString().padLeft(2, '0');
    final minute = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year} · $hour:$minute';
  }
}

class NotificationComposerPage extends StatefulWidget {
  const NotificationComposerPage({super.key, required this.store});
  final AppStore store;

  @override
  State<NotificationComposerPage> createState() => _NotificationComposerPageState();
}

class _NotificationComposerPageState extends State<NotificationComposerPage> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  final _search = TextEditingController();
  final _selectedPeople = <String>{};
  String _category = 'general';
  String _priority = 'normal';
  String _audience = 'all';
  String? _groupId;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (widget.store is! ProductionAppStore || _saving) return;
    if (_title.text.trim().length < 3 || _message.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Add a title and message before sending.'),
      ));
      return;
    }
    if (_audience == 'group' && _groupId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Choose a group to receive this update.'),
      ));
      return;
    }
    if (_audience == 'people' && _selectedPeople.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Choose at least one worker.'),
      ));
      return;
    }
    setState(() => _saving = true);
    try {
      await (widget.store as ProductionAppStore).sendSystemNotificationRemote(
        title: _title.text,
        message: _message.text,
        category: _category,
        priority: _priority,
        audience: _audience,
        groupId: _audience == 'group' ? _groupId : null,
        recipientIds: _audience == 'people' ? _selectedPeople.toList() : const [],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('System update sent.'),
      ));
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update was not sent: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.store.people.where((person) => person.isActive && !person.isDeleted).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final search = _search.text.trim().toLowerCase();
    final visiblePeople = people.where((person) => search.isEmpty ||
        person.name.toLowerCase().contains(search) ||
        person.username.toLowerCase().contains(search)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Send a system update')),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          _sectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _FormLabel('UPDATE DETAILS'),
            const SizedBox(height: 13),
            TextField(controller: _title, maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Title',
                hintText: 'e.g. Site schedule update')),
            const SizedBox(height: 10),
            TextField(controller: _message, maxLength: 2000, minLines: 4, maxLines: 7,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Message',
                hintText: 'Explain what is happening and what workers need to know.')),
          ])),
          const SizedBox(height: 12),
          _sectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _FormLabel('TYPE AND PRIORITY'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items: const [
                DropdownMenuItem(value: 'general', child: Text('General')),
                DropdownMenuItem(value: 'operations', child: Text('Operations')),
                DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')),
                DropdownMenuItem(value: 'safety', child: Text('Safety')),
              ],
              onChanged: (value) => setState(() => _category = value ?? 'general'),
            ),
            const SizedBox(height: 11),
            DropdownButtonFormField<String>(
              value: _priority,
              decoration: const InputDecoration(labelText: 'Priority'),
              items: const [
                DropdownMenuItem(value: 'normal', child: Text('Normal')),
                DropdownMenuItem(value: 'important', child: Text('Important')),
                DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
              ],
              onChanged: (value) => setState(() => _priority = value ?? 'normal'),
            ),
          ])),
          const SizedBox(height: 12),
          _sectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _FormLabel('RECIPIENTS'),
            const SizedBox(height: 9),
            Wrap(spacing: 7, runSpacing: 7, children: [
              _audienceChip('Everyone', 'all'),
              _audienceChip('One group', 'group'),
              _audienceChip('Selected people', 'people'),
            ]),
            if (_audience == 'group') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _groupId,
                decoration: const InputDecoration(labelText: 'Group'),
                hint: const Text('Choose a group'),
                items: widget.store.groups.map((group) => DropdownMenuItem(
                  value: group.id, child: Text(group.name, overflow: TextOverflow.ellipsis),
                )).toList(),
                onChanged: (value) => setState(() => _groupId = value),
              ),
              if (widget.store.groups.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text(
                  'There are no active groups to select.', style: TextStyle(color: cyMuted, fontSize: 11))),
            ],
            if (_audience == 'people') ...[
              const SizedBox(height: 12),
              TextField(controller: _search, onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search workers')),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 290),
                decoration: BoxDecoration(border: Border.all(color: cyLine),
                  borderRadius: BorderRadius.circular(13)),
                child: visiblePeople.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(20),
                        child: Text('No workers match this search.', style: TextStyle(color: cyMuted))))
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: visiblePeople.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 54),
                        itemBuilder: (context, index) {
                          final person = visiblePeople[index];
                          return CheckboxListTile(
                            dense: true,
                            value: _selectedPeople.contains(person.id),
                            activeColor: cyOrange,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(person.name, style: const TextStyle(
                              color: cyNavy, fontWeight: FontWeight.w800, fontSize: 12)),
                            subtitle: Text(person.username, style: const TextStyle(fontSize: 10)),
                            onChanged: (selected) => setState(() {
                              if (selected == true) {
                                if (_selectedPeople.length < 500) _selectedPeople.add(person.id);
                              } else {
                                _selectedPeople.remove(person.id);
                              }
                            }),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 7),
              Text('${_selectedPeople.length} worker${_selectedPeople.length == 1 ? '' : 's'} selected',
                style: const TextStyle(color: cyMuted, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ])),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _saving ? null : _send,
            icon: _saving
                ? const SizedBox.square(dimension: 17,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded),
            label: Text(_saving ? 'Sending…' : 'Send update'),
          ),
          const SizedBox(height: 8),
          const Text('The update will appear in the selected workers’ web and Android inboxes.',
            textAlign: TextAlign.center, style: TextStyle(color: cyMuted, fontSize: 10, height: 1.5)),
        ],
      )),
    );
  }

  Widget _audienceChip(String label, String value) => ChoiceChip(
        label: Text(label),
        selected: _audience == value,
        selectedColor: cyOrangeSoft,
        onSelected: (_) => setState(() => _audience = value),
      );

  Widget _sectionCard({required Widget child}) => Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cyLine)),
        child: child,
      );
}

class _FormLabel extends StatelessWidget {
  const _FormLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Text(label, style: const TextStyle(
    color: cyOrange, fontSize: 9, letterSpacing: 1.4, fontWeight: FontWeight.w900));
}
