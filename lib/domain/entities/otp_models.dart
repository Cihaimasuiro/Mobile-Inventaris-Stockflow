import 'enums.dart';

/// Metadata hasil pengiriman OTP (PRD Fase 2: FR-23, FR-24, Section 13.6).
class OtpSendResult {
  const OtpSendResult({
    required this.destination,
    required this.channel,
    required this.purpose,
    required this.expiresAt,
    this.cooldownSeconds = 60,
    this.remainingResends = 3,
  });

  final String destination;
  final OtpChannel channel;
  final OtpPurpose purpose;
  final DateTime expiresAt;
  final int cooldownSeconds;
  final int remainingResends;
}
