// ignore_for_file: public_member_api_docs, sort_constructors_first
class UserEntity {
  final num? id;
  final String? firstName;
  final String? middleName;
  final String? lastName;
  final String? bio;
  final int? age;
  final int? trial;
  final String? username;
  final String? email;
  final String? password;
  final String? role;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? status;
  final String? profileImage;
  final int? courseId;
  final String? university;
  final String? purpose;
  final DateTime? dateOfExamination;

  /// Date of birth as `yyyy-MM-dd`; collected at sign-up.
  final String? birthDate;

  /// Full address collected at sign-up; used on receipts.
  final String? fullAddress;

  /// Optional affiliate referral code entered or captured at sign-up.
  final String? referralCode;
  UserEntity({
    this.id,
    this.firstName,
    this.middleName,
    this.lastName,
    this.bio,
    this.age,
    this.trial,
    this.username,
    this.email,
    this.password,
    this.role,
    this.createdAt,
    this.updatedAt,
    this.status,
    this.profileImage,
    this.courseId,
    this.university,
    this.purpose,
    this.dateOfExamination,
    this.birthDate,
    this.fullAddress,
    this.referralCode,
  });
}
