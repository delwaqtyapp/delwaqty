// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_model.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_UserModel _$UserModelFromJson(Map<String, dynamic> json) => _UserModel(
  id: json['id'] as String,
  email: json['email'] as String,
  fullName: json['fullName'] as String?,
  username: json['username'] as String?,
  phone: json['phone'] as String?,
  contactPhone: json['contactPhone'] as String?,
  avatarUrl: json['avatarUrl'] as String?,
  language: json['language'] as String? ?? 'en',
  isOnboarded: json['isOnboarded'] as bool? ?? false,
  isBiometricEnabled: json['isBiometricEnabled'] as bool? ?? false,
  role: json['role'] as String? ?? 'customer',
  userType:
      $enumDecodeNullable(_$UserTypeEnumMap, json['userType']) ??
      UserType.customer,
  verificationStatus:
      $enumDecodeNullable(
        _$VerificationStatusEnumMap,
        json['verificationStatus'],
      ) ??
      VerificationStatus.pending,
  verifiedBadge: json['verifiedBadge'] as bool? ?? false,
  verifiedBadgeAt: json['verifiedBadgeAt'] == null
      ? null
      : DateTime.parse(json['verifiedBadgeAt'] as String),
  idCardUrl: json['idCardUrl'] as String?,
  profilePhotoUrl: json['profilePhotoUrl'] as String?,
  tradeLicenseUrl: json['tradeLicenseUrl'] as String?,
  drivingLicenseUrl: json['drivingLicenseUrl'] as String?,
  rejectionReason: json['rejectionReason'] as String?,
  dateOfBirth: json['dateOfBirth'] == null
      ? null
      : DateTime.parse(json['dateOfBirth'] as String),
  createdAt: DateTime.parse(json['createdAt'] as String),
  updatedAt: json['updatedAt'] == null
      ? null
      : DateTime.parse(json['updatedAt'] as String),
);

Map<String, dynamic> _$UserModelToJson(_UserModel instance) =>
    <String, dynamic>{
      'id': instance.id,
      'email': instance.email,
      'fullName': instance.fullName,
      'username': instance.username,
      'phone': instance.phone,
      'contactPhone': instance.contactPhone,
      'avatarUrl': instance.avatarUrl,
      'language': instance.language,
      'isOnboarded': instance.isOnboarded,
      'isBiometricEnabled': instance.isBiometricEnabled,
      'role': instance.role,
      'userType': _$UserTypeEnumMap[instance.userType]!,
      'verificationStatus':
          _$VerificationStatusEnumMap[instance.verificationStatus]!,
      'verifiedBadge': instance.verifiedBadge,
      'verifiedBadgeAt': instance.verifiedBadgeAt?.toIso8601String(),
      'idCardUrl': instance.idCardUrl,
      'profilePhotoUrl': instance.profilePhotoUrl,
      'tradeLicenseUrl': instance.tradeLicenseUrl,
      'drivingLicenseUrl': instance.drivingLicenseUrl,
      'rejectionReason': instance.rejectionReason,
      'dateOfBirth': instance.dateOfBirth?.toIso8601String(),
      'createdAt': instance.createdAt.toIso8601String(),
      'updatedAt': instance.updatedAt?.toIso8601String(),
    };

const _$UserTypeEnumMap = {
  UserType.admin: 'admin',
  UserType.owner: 'owner',
  UserType.merchant: 'merchant',
  UserType.provider: 'provider',
  UserType.driver: 'driver',
  UserType.delivery: 'delivery',
  UserType.customer: 'customer',
};

const _$VerificationStatusEnumMap = {
  VerificationStatus.pending: 'pending',
  VerificationStatus.approved: 'approved',
  VerificationStatus.rejected: 'rejected',
};
