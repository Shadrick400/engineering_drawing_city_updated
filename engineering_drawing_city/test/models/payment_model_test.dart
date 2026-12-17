import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:engineering_drawing_city/models/payment_model.dart';

void main() {
  group('PaymentModel', () {
    final submittedAt = DateTime.utc(2026, 12, 1, 9, 30);

    test('reads Airtel and MTN provider payment metadata from Firestore', () {
      final payment = PaymentModel.fromMap('payment-1', {
        'userId': 'student-1',
        'amount': 50,
        'paymentReference': 'MTN mobile-money push',
        'provider': 'MTN',
        'providerReference': 'provider-ref-1',
        'phoneLast4': '1234',
        'requestId': 'request-1',
        'providerStatus': 'successful',
        'paymentMethod': 'mobile_money_push',
        'status': 'approved',
        'submittedAt': Timestamp.fromDate(submittedAt),
      });

      expect(payment.provider, 'MTN');
      expect(payment.providerReference, 'provider-ref-1');
      expect(payment.phoneLast4, '1234');
      expect(payment.requestId, 'request-1');
      expect(payment.providerStatus, 'successful');
      expect(payment.paymentMethod, 'mobile_money_push');
      expect(payment.status, 'approved');
      expect(payment.isProviderVerified, isTrue);
      expect(payment.amount, 50.0);
      expect(payment.submittedAt.isAtSameMomentAs(submittedAt), isTrue);
    });

    test('keeps legacy payment documents readable when provider fields are absent', () {
      final payment = PaymentModel.fromMap('legacy-payment', {
        'userId': 'student-2',
        'amount': 50,
        'paymentReference': 'legacy-reference',
        'status': 'pending',
        'submittedAt': submittedAt.toIso8601String(),
      });

      expect(payment.provider, isNull);
      expect(payment.providerReference, isNull);
      expect(payment.providerStatus, isNull);
      expect(payment.status, 'pending');
      expect(payment.isProviderVerified, isFalse);
      expect(payment.submittedAt, submittedAt);
    });


    test('does not count an admin-approved record without provider confirmation as paid', () {
      final payment = PaymentModel.fromMap('unverified-payment', {
        'userId': 'student-4',
        'amount': 50,
        'paymentReference': 'manual-reference',
        'status': 'approved',
        'provider': 'MTN',
        'submittedAt': submittedAt.toIso8601String(),
      });

      expect(payment.isProviderVerified, isFalse);
    });

    test('serializes provider details for round-trip reads', () {
      final payment = PaymentModel(
        id: 'payment-2',
        userId: 'student-3',
        amount: 50,
        paymentReference: 'AIRTEL mobile-money push',
        provider: 'AIRTEL',
        providerReference: 'provider-ref-2',
        phoneLast4: '9876',
        requestId: 'request-2',
        providerStatus: 'pending',
        paymentMethod: 'mobile_money_push',
        status: 'pending',
        submittedAt: submittedAt,
      );

      final restored = PaymentModel.fromMap(payment.id, payment.toMap());

      expect(restored.provider, 'AIRTEL');
      expect(restored.providerReference, 'provider-ref-2');
      expect(restored.phoneLast4, '9876');
      expect(restored.requestId, 'request-2');
      expect(restored.providerStatus, 'pending');
      expect(restored.paymentMethod, 'mobile_money_push');
    });
  });
}
