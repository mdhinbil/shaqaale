// Shaqaale data shapes. Kept loosely typed and JSON-round-trippable so they
// store cleanly in shared_preferences and later sync to the cloud unchanged.

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse((v ?? '').toString()) ?? 0;
}

int _int(dynamic v) {
  if (v is num) return v.toInt();
  return int.tryParse((v ?? '').toString()) ?? 0;
}

class Employee {
  String id, name, phone, email, dept, position, currency, status, hired, gender, note;
  String username, password; // optional self-service login
  String photo; // base64-encoded profile photo (compressed), or ''
  String pin; // entrance-kiosk check-in PIN (digits), or ''
  double salary; // base monthly salary, in `currency`

  Employee({
    required this.id,
    required this.name,
    this.phone = '',
    this.email = '',
    this.dept = '',
    this.position = '',
    this.currency = 'USD',
    this.status = 'active', // active | inactive
    this.hired = '',
    this.gender = '',
    this.note = '',
    this.username = '',
    this.password = '',
    this.photo = '',
    this.pin = '',
    this.salary = 0,
  });

  factory Employee.fromJson(Map<String, dynamic> j) => Employee(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        email: (j['email'] ?? '').toString(),
        dept: (j['dept'] ?? '').toString(),
        position: (j['position'] ?? '').toString(),
        currency: (j['currency'] ?? 'USD').toString(),
        status: (j['status'] ?? 'active').toString(),
        hired: (j['hired'] ?? '').toString(),
        gender: (j['gender'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
        username: (j['username'] ?? '').toString(),
        password: (j['password'] ?? '').toString(),
        photo: (j['photo'] ?? '').toString(),
        pin: (j['pin'] ?? '').toString(),
        salary: _num(j['salary']),
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'phone': phone, 'email': email, 'dept': dept,
        'position': position, 'currency': currency, 'status': status,
        'hired': hired, 'gender': gender, 'note': note,
        'username': username, 'password': password, 'photo': photo,
        'pin': pin, 'salary': salary,
      };

  bool get active => status == 'active';
}

/// One attendance mark for an employee on a day (yyyy-mm-dd), with optional
/// check-in / check-out clock times ("HH:mm", or '' when not recorded).
class Attendance {
  String id, empId, date, status; // present | absent | late | leave
  String checkIn, checkOut;
  Attendance({
    required this.id,
    required this.empId,
    required this.date,
    this.status = 'present',
    this.checkIn = '',
    this.checkOut = '',
  });

  factory Attendance.fromJson(Map<String, dynamic> j) => Attendance(
        id: (j['id'] ?? '').toString(),
        empId: (j['empId'] ?? '').toString(),
        date: (j['date'] ?? '').toString(),
        status: (j['status'] ?? 'present').toString(),
        checkIn: (j['checkIn'] ?? '').toString(),
        checkOut: (j['checkOut'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'empId': empId, 'date': date, 'status': status,
        'checkIn': checkIn, 'checkOut': checkOut,
      };

  bool get checkedIn => checkIn.isNotEmpty;
  bool get checkedOut => checkOut.isNotEmpty;

  /// Minutes between check-in and check-out (0 if either is missing).
  int get workedMinutes {
    final a = hhmmToMinutes(checkIn), b = hhmmToMinutes(checkOut);
    if (a == null || b == null || b < a) return 0;
    return b - a;
  }
}

/// "08:30" -> 510, or null if not a valid time.
int? hhmmToMinutes(String s) {
  final p = s.split(':');
  if (p.length != 2) return null;
  final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}

/// 538 -> "8h 58m".
String fmtMinutes(int m) => m < 60 ? '${m}m' : '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';

/// A leave request. from/to are yyyy-mm-dd.
class Leave {
  String id, empId, type, from, to, status, note; // status: pending|approved|rejected
  String reply; // admin's reason / comment when deciding
  String by; // 'staff' when the employee requested it, else 'admin'
  Leave({
    this.reply = '',
    this.by = 'admin',
    required this.id,
    required this.empId,
    this.type = 'Annual',
    this.from = '',
    this.to = '',
    this.status = 'pending',
    this.note = '',
  });

  factory Leave.fromJson(Map<String, dynamic> j) => Leave(
        id: (j['id'] ?? '').toString(),
        empId: (j['empId'] ?? '').toString(),
        type: (j['type'] ?? 'Annual').toString(),
        from: (j['from'] ?? '').toString(),
        to: (j['to'] ?? '').toString(),
        status: (j['status'] ?? 'pending').toString(),
        note: (j['note'] ?? '').toString(),
        reply: (j['reply'] ?? '').toString(),
        by: (j['by'] ?? 'admin').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'empId': empId, 'type': type, 'from': from, 'to': to,
        'status': status, 'note': note, 'reply': reply, 'by': by,
      };

  int get days {
    final a = DateTime.tryParse(from), b = DateTime.tryParse(to);
    if (a == null || b == null) return 0;
    return b.difference(a).inDays + 1;
  }
}

/// One line on a payslip: a named earning (deduct=false) or deduction (true).
class PayItem {
  String label;
  double amount;
  bool deduct;
  PayItem({required this.label, this.amount = 0, this.deduct = false});

  factory PayItem.fromJson(Map<String, dynamic> j) => PayItem(
        label: (j['label'] ?? '').toString(),
        amount: _num(j['amount']),
        deduct: j['deduct'] == true,
      );

  Map<String, dynamic> toJson() =>
      {'label': label, 'amount': amount, 'deduct': deduct};
}

/// A generated payslip for an employee for a month (yyyy-mm).
class Payslip {
  String id, empId, empName, month, currency;
  double base;
  List<PayItem> items;

  Payslip({
    required this.id,
    required this.empId,
    required this.empName,
    required this.month,
    this.currency = 'USD',
    this.base = 0,
    List<PayItem>? items,
  }) : items = items ?? [];

  factory Payslip.fromJson(Map<String, dynamic> j) {
    final items = <PayItem>[];
    final raw = j['items'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) items.add(PayItem.fromJson(Map<String, dynamic>.from(e)));
      }
    } else {
      // Migrate the old single allowances/deductions figures into line items.
      final a = _num(j['allowances']);
      final d = _num(j['deductions']);
      if (a != 0) items.add(PayItem(label: 'Allowance', amount: a));
      if (d != 0) items.add(PayItem(label: 'Deduction', amount: d, deduct: true));
    }
    return Payslip(
      id: (j['id'] ?? '').toString(),
      empId: (j['empId'] ?? '').toString(),
      empName: (j['empName'] ?? '').toString(),
      month: (j['month'] ?? '').toString(),
      currency: (j['currency'] ?? 'USD').toString(),
      base: _num(j['base']),
      items: items,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'empId': empId, 'empName': empName, 'month': month,
        'currency': currency, 'base': base,
        'items': items.map((e) => e.toJson()).toList(),
      };

  double get earnings =>
      items.where((i) => !i.deduct).fold(0.0, (a, i) => a + i.amount);
  double get deductions =>
      items.where((i) => i.deduct).fold(0.0, (a, i) => a + i.amount);
  double get net => base + earnings - deductions;
}

/// A company message (announcement / staff message). Shared in the company's
/// synced data, shown newest-last like a chat.
class Message {
  String id, senderId, senderName, senderRole, text;
  String co; // owning company (cloud uid); '' = legacy / unlinked device
  int ts;
  Message({
    this.co = '',
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.text,
    required this.ts,
  });

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        id: (j['id'] ?? '').toString(),
        senderId: (j['senderId'] ?? '').toString(),
        senderName: (j['senderName'] ?? '').toString(),
        senderRole: (j['senderRole'] ?? 'staff').toString(),
        text: (j['text'] ?? '').toString(),
        co: (j['co'] ?? '').toString(),
        ts: _int(j['ts']),
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'senderId': senderId, 'senderName': senderName,
        'senderRole': senderRole, 'text': text, 'ts': ts, 'co': co,
      };

  DateTime get when => DateTime.fromMillisecondsSinceEpoch(ts);
  bool get isAdmin => senderRole == 'admin';
}

class Account {
  String id, name, username, password, role; // role: admin | hr
  Account({
    required this.id,
    required this.name,
    required this.username,
    required this.password,
    this.role = 'hr',
  });

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        username: (j['username'] ?? '').toString(),
        password: (j['password'] ?? '').toString(),
        role: (j['role'] ?? 'hr').toString(),
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'username': username, 'password': password, 'role': role};
}
