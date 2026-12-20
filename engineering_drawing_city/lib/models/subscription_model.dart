import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionModel {
  final String id;
  final String userId;
  final String status; // 'active', 'expired', 'pending'
  final DateTime startDate;
  final DateTime expiryDate;
  final double amount;
  final String paymentReference;
  final String source; // 'payment' or 'admin_free'
  final String? approvedBy;
  final DateTime createdAt;

  SubscriptionModel({
    required this.id,
    required this.userId,
    required this.status,
    required this.startDate,
    required this.expiryDate,
    required this.amount,
    required this.paymentReference,
    this.source = 'payment',
    this.approvedBy,
    required this.createdAt,
  });

  /// Adds one calendar month and clamps month-end dates (for example,
  /// 31 January becomes the final day of February).
  static DateTime addOneCalendarMonth(DateTime value) {
    final targetMonth = DateTime(value.year, value.month + 1, 1);
    final lastDay = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
    final day = value.day > lastDay ? lastDay : value.day;
    return DateTime(
      targetMonth.year,
      targetMonth.month,
      day,
      value.hour,
      value.minute,
      value.second,
      value.millisecond,
      value.microsecond,
    );
  }

  static DateTime _readDate(dynamic value, DateTime fallback) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? fallback;
    return fallback;
  }

  factory SubscriptionModel.fromMap(String id, Map<String, dynamic> data) {
    final now = DateTime.now();
    return SubscriptionModel(
      id: id,
      userId: data['userId'] ?? '',
      status: data['status'] ?? 'pending',
      startDate: _readDate(data['startDate'], now),
      expiryDate: _readDate(data['expiryDate'], addOneCalendarMonth(now)),
      amount: (data['amount'] ?? 0.0).toDouble(),
      paymentReference: data['paymentReference'] ?? '',
      source: data['source'] as String? ?? 'payment',
      approvedBy: data['approvedBy'],
      createdAt: _readDate(data['createdAt'], now),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'status': status,
      'startDate': Timestamp.fromDate(startDate),
      'expiryDate': Timestamp.fromDate(expiryDate),
      'amount': amount,
      'paymentReference': paymentReference,
      'source': source,
      'approvedBy': approvedBy,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }
}
