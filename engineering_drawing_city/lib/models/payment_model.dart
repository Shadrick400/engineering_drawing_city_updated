import 'package:cloud_firestore/cloud_firestore.dart';

class PaymentModel {
  final String id;
  final String userId;
  final double amount;
  final String paymentReference;
  final String? proofUrl;
  final String status; // 'pending', 'approved', 'rejected'
  final DateTime submittedAt;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String? provider;
  final String? providerReference;
  final String? phoneLast4;
  final String? requestId;
  final String? providerStatus;
  final String? paymentMethod;

  PaymentModel({
    required this.id,
    required this.userId,
    required this.amount,
    required this.paymentReference,
    this.proofUrl,
    required this.status,
    required this.submittedAt,
    this.reviewedAt,
    this.reviewedBy,
    this.provider,
    this.providerReference,
    this.phoneLast4,
    this.requestId,
    this.providerStatus,
    this.paymentMethod,
  });

  static DateTime? _readDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  factory PaymentModel.fromMap(String id, Map<String, dynamic> data) {
    return PaymentModel(
      id: id,
      userId: data['userId'] ?? '',
      amount: (data['amount'] ?? 0.0).toDouble(),
      paymentReference: data['paymentReference'] ?? '',
      proofUrl: data['proofUrl'],
      status: data['status'] ?? 'pending',
      submittedAt: _readDate(data['submittedAt']) ?? DateTime.now(),
      reviewedAt: _readDate(data['reviewedAt']),
      reviewedBy: data['reviewedBy'],
      provider: data['provider'] as String?,
      providerReference: data['providerReference'] as String?,
      phoneLast4: data['phoneLast4'] as String?,
      requestId: data['requestId'] as String?,
      providerStatus: data['providerStatus'] as String?,
      paymentMethod: data['paymentMethod'] as String?,
    );
  }

  /// A payment counts as paid only after trusted provider confirmation.
  bool get isProviderVerified =>
      status.toLowerCase() == 'approved' &&
      (providerStatus ?? '').toLowerCase() == 'successful' &&
      amount == 50.0 &&
      ['AIRTEL', 'MTN'].contains((provider ?? '').toUpperCase());

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'amount': amount,
      'paymentReference': paymentReference,
      'proofUrl': proofUrl,
      'status': status,
      'submittedAt': submittedAt.toIso8601String(),
      'reviewedAt': reviewedAt?.toIso8601String(),
      'reviewedBy': reviewedBy,
      'provider': provider,
      'providerReference': providerReference,
      'phoneLast4': phoneLast4,
      'requestId': requestId,
      'providerStatus': providerStatus,
      'paymentMethod': paymentMethod,
    };
  }
}