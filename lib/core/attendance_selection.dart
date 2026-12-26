import 'dart:convert';
import 'dart:typed_data';
import 'app_store.dart';
import 'payroll.dart';

/// Filters whole reports, so a worker match always retains the full team register.
class AttendanceSelection {
  AttendanceSelection._();

  static bool allowed(AppStore store, AttendanceReport report) =>
      store.signedIn && store.isCurrentAttendance(report) && store.canInspectAttendance(report) &&
      (store.isAdmin || report.authorId==store.currentUserId || report.reviewEngineerId==store.currentUserId);

  static bool matches(AppStore store, AttendanceReport a, {String? from, String? through,
      String? groupId, String? teamId, String query='', String permitFilter='all',bool? engineerApproved}) {
    if (engineerApproved!=null && (a.reviewEngineerId!=store.currentUserId ||
        !store.canReviewGroup(a.groupId) || a.approvals.containsKey(store.currentUserId)!=engineerApproved)) return false;
    if (from!=null && (a.date.compareTo(from)<0 || a.date.compareTo(through??from)>0)) return false;
    if (groupId!=null && a.groupId!=groupId || teamId!=null && a.teamId!=teamId) return false;
    final hasNumber=RegExp(r'^[0-9]{5}$').hasMatch(a.permit?.code??'');
    if (permitFilter=='verified' && !hasNumber || permitFilter=='missing' && hasNumber) return false;
    final term=query.trim().toLowerCase();
    if (term.isEmpty) return true;
    return [
      a.date, a.permit?.code??'', groupName(store,a), a.teamName, a.workplace, a.workedUnderCompany,
      a.reviewEngineerName, a.publisherName, store.person(a.authorId).name,
      ...a.present.keys.map((id) => (a.memberNames[id]??store.person(id).name)+' '+store.person(id).username)
    ].any((value)=>value.toLowerCase().contains(term));
  }

  static String groupName(AppStore store, AttendanceReport a) {
    if (a.groupName.isNotEmpty) return a.groupName;
    return store.groups.where((g)=>g.id==a.groupId).firstOrNull?.name??'Archived group';
  }

  static String _cell(String input) {
    var value=input.replaceAll(RegExp(r'[\r\n\t]'),' ').trim();
    if (value.isNotEmpty && '=+-@'.contains(value[0])) value="'"+value;
    return '"'+value.replaceAll('"','""')+'"';
  }

  static Uint8List csv(AppStore store, List<AttendanceReport> reports) {
    if (reports.isEmpty || reports.any((a)=>!allowed(store,a))) {
      throw StateError('This report is unavailable.');
    }
    final out=StringBuffer('\uFEFFDate,Group,Team,Worker,Status,Working days,Regular hours,Overtime hours,Total hours,Permit number,Workplace,Company,Worked under,Published by,Review,Approved by\r\n');
    for (final a in reports) {
      final reviewers=a.approvals.values.map((r)=>r.engineerName).join(', ');
      for (final entry in a.present.entries) {
        final id=entry.key, total=a.hoursFor(id), overtime=a.overtimeFor(id);
        out.write([
          a.date,_cell(groupName(store,a)),_cell(a.teamName),_cell(a.memberNames[id]??store.person(id).name),
          entry.value?'Present':'Absent',total>=8?'1':'0',hourLabel(total-overtime),hourLabel(overtime),hourLabel(total),
          _cell(a.permit?.code??''),_cell(a.workplace),_cell(a.workedUnderCompany),_cell(a.reviewEngineerName),
          _cell(a.publisherName.isEmpty?store.person(a.authorId).name:a.publisherName),
          a.isCytech?'Published':reviewers.isEmpty?'Pending':'Approved',_cell(reviewers)
        ].join(',')+'\r\n');
      }
    }
    return Uint8List.fromList(utf8.encode(out.toString()));
  }
}
