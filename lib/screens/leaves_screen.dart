import 'package:flutter/material.dart';
import '../main.dart';
import '../models/models.dart';

class LeavesScreen extends StatefulWidget {
  const LeavesScreen({super.key});
  @override
  State<LeavesScreen> createState() => _LeavesScreenState();
}

class _LeavesScreenState extends State<LeavesScreen> {
  Color _c(String s) => switch (s) {
        'approved' => const Color(0xFF1A7A4F),
        'rejected' => const Color(0xFFC62F16),
        _ => const Color(0xFF8A5A00),
      };
  String _l(String s) => switch (s) {
        'approved' => t('Approved', 'La ansixiyay'),
        'rejected' => t('Rejected', 'La diiday'),
        _ => t('Pending', 'Sugaya'),
      };

  Future<void> _add() async {
    if (store.employees.isEmpty) return;
    final saved = await showLeaveRequestSheet(context);
    if (saved && mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _refresh(); // pick up requests staff sent from their phones
  }

  Future<void> _refresh() async {
    await store.refreshFromCloud();
    if (mounted) setState(() {});
  }

  Future<void> _set(Leave l, String status) async {
    final reply = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(status == 'approved'
            ? t('Approve leave?', 'Ansixi fasaxa?')
            : t('Reject leave?', 'Diid fasaxa?')),
        content: TextField(
          controller: reply,
          maxLines: 2,
          decoration: InputDecoration(
              labelText: status == 'approved'
                  ? t('Comment (optional)', 'Faallo (ikhtiyaari)')
                  : t('Reason (optional)', 'Sababta (ikhtiyaari)')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t('Cancel', 'Jooji'))),
          FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor:
                      status == 'approved' ? kGreen : const Color(0xFFC62F16)),
              onPressed: () => Navigator.pop(context, true),
              child: Text(status == 'approved'
                  ? t('Approve', 'Ansixi')
                  : t('Reject', 'Diid'))),
        ],
      ),
    );
    if (ok != true) return;
    await store.decideLeave(l.id, status, reply.text);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Pending first (newest first), then decided ones.
    final list = [...store.leaves]..sort((a, b) {
        final pa = a.status == 'pending' ? 0 : 1;
        final pb = b.status == 'pending' ? 0 : 1;
        if (pa != pb) return pa.compareTo(pb);
        return b.id.compareTo(a.id);
      });
    return Scaffold(
      appBar: AppBar(title: Text(t('Leave requests', 'Codsiyada fasaxa'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(t('Request', 'Codso')),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: list.isEmpty
          ? ListView(children: [
              const SizedBox(height: 160),
              Center(
                  child: Text(t('No leave requests', 'Codsi fasax ma jiro'),
                      style: const TextStyle(color: Color(0xFF6B7688)))),
            ])
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final l = list[i];
                final emp = store.empById(l.empId);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(emp?.name ?? '—',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 14)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                                color: _c(l.status).withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(20)),
                            child: Text(_l(l.status),
                                style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: _c(l.status))),
                          ),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                            '${l.type} · ${l.from} → ${l.to} · ${l.days} ${t('days', 'maalmood')}',
                            style: const TextStyle(
                                fontSize: 12.5, color: Color(0xFF5C6B82))),
                        if (l.by == 'staff')
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                                t('Requested by the staff member',
                                    'Shaqaalaha ayaa codsaday'),
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: kBlue)),
                          ),
                        if (l.note.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(l.note,
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF8B97A8))),
                          ),
                        if (l.reply.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('${t('Reply', 'Jawaab')}: ${l.reply}',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _c(l.status))),
                          ),
                        if (l.status == 'pending')
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Row(children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => _set(l, 'rejected'),
                                  style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFC62F16),
                                      side: const BorderSide(
                                          color: Color(0xFFC62F16))),
                                  child: Text(t('Reject', 'Diid')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton(
                                  onPressed: () => _set(l, 'approved'),
                                  style: FilledButton.styleFrom(
                                      backgroundColor: kGreen),
                                  child: Text(t('Approve', 'Ansixi')),
                                ),
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ),
    );
  }
}

/// Opens the leave-request form. With [empId] (a staff member asking for
/// themself) the employee is fixed; otherwise the admin picks one.
Future<bool> showLeaveRequestSheet(BuildContext context, {String? empId}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _LeaveSheet(fixedEmpId: empId),
  );
  return r == true;
}

class _LeaveSheet extends StatefulWidget {
  final String? fixedEmpId;
  const _LeaveSheet({this.fixedEmpId});
  @override
  State<_LeaveSheet> createState() => _LeaveSheetState();
}

class _LeaveSheetState extends State<_LeaveSheet> {
  String _empId = '';
  String _type = 'Annual';
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _empId = widget.fixedEmpId ??
        (store.employees.isNotEmpty ? store.employees.first.id : '');
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _note.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _pickDate(TextEditingController c) async {
    final now = DateTime.now();
    final init = DateTime.tryParse(c.text.trim()) ??
        DateTime.tryParse(_from.text.trim()) ??
        now;
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (d == null) return;
    setState(() {
      c.text = store.fmtDate(d);
      if (identical(c, _from) && _to.text.trim().isEmpty) _to.text = c.text;
    });
  }

  Future<void> _save() async {
    final from = DateTime.tryParse(_from.text.trim());
    final to = DateTime.tryParse(_to.text.trim());
    if (_empId.isEmpty || from == null || to == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('Choose the from and to dates',
              'Dooro taariikhda laga bilaabayo iyo ta lagu dhammaynayo'))));
      return;
    }
    if (to.isBefore(from)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t("'To' can't be before 'From'",
              "'Ilaa' ma noqon karto ka hor 'Laga'"))));
      return;
    }
    setState(() => _busy = true);
    await store.requestLeave(_empId, _type, store.fmtDate(from),
        store.fmtDate(to), _note.text.trim());
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: kBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              16, 12, 16, 16 + MediaQuery.of(context).padding.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                        color: const Color(0xFFC3CBD6),
                        borderRadius: BorderRadius.circular(3))),
              ),
              const SizedBox(height: 16),
              Text(t('New leave request', 'Codsi fasax cusub'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800, color: kNavy)),
              const SizedBox(height: 14),
              if (widget.fixedEmpId == null)
              DropdownButtonFormField<String>(
                value: _empId.isEmpty ? null : _empId,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: t('Employee', 'Shaqaale')),
                items: [
                  for (final e in store.employees)
                    DropdownMenuItem(value: e.id, child: Text(e.name)),
                ],
                onChanged: (v) => setState(() => _empId = v ?? _empId),
              ),
              if (widget.fixedEmpId == null) const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: _type,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('Type', 'Nooca')),
                items: const [
                  DropdownMenuItem(value: 'Annual', child: Text('Annual')),
                  DropdownMenuItem(value: 'Sick', child: Text('Sick')),
                  DropdownMenuItem(value: 'Unpaid', child: Text('Unpaid')),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _from,
                        readOnly: true,
                        onTap: () => _pickDate(_from),
                        decoration: InputDecoration(
                            suffixIcon: const Icon(Icons.calendar_today, size: 18),
                            labelText: t('From', 'Laga')))),
                const SizedBox(width: 10),
                Expanded(
                    child: TextField(
                        controller: _to,
                        readOnly: true,
                        onTap: () => _pickDate(_to),
                        decoration: InputDecoration(
                            suffixIcon: const Icon(Icons.calendar_today, size: 18),
                            labelText: t('To', 'Ilaa')))),
              ]),
              const SizedBox(height: 10),
              TextField(
                  controller: _note,
                  decoration: InputDecoration(
                      labelText: t('Reason / note', 'Sababta / qoraal'))),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Text(widget.fixedEmpId != null
                        ? t('Send request', 'Dir codsiga')
                        : t('Submit', 'Gudbi'))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
