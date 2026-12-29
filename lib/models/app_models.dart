import 'package:flutter/cupertino.dart';

enum UserRole { customer, salesAdvisor, accounting, management, admin }

extension UserRolePermissions on UserRole {
  bool get isStaff => this != UserRole.customer;

  bool get canSeePromissoryNotes =>
      this == UserRole.accounting ||
      this == UserRole.management ||
      this == UserRole.admin;

  bool get canManageAllCustomers => canSeePromissoryNotes;

  bool get isSalesAdvisor => this == UserRole.salesAdvisor;
}

enum NoteStatus { paid, pending, overdue, verifying }

extension NoteStatusExtension on NoteStatus {
  String get label {
    switch (this) {
      case NoteStatus.paid:
        return 'Ödendi';
      case NoteStatus.pending:
        return 'Bekliyor';
      case NoteStatus.overdue:
        return 'Gecikmiş';
      case NoteStatus.verifying:
        return 'İnceleniyor';
    }
  }

  Color get color {
    switch (this) {
      case NoteStatus.paid:
        return const Color(0xFF30D158); // iOS System Green
      case NoteStatus.pending:
        return const Color(0xFF64D2FF); // iOS System Cyan/Blue
      case NoteStatus.overdue:
        return const Color(0xFFFF453A); // iOS System Red
      case NoteStatus.verifying:
        return const Color(0xFFFFD60A); // iOS System Yellow/Amber
    }
  }

  Color get bgColor {
    switch (this) {
      case NoteStatus.paid:
        return const Color(0xFF30D158).withValues(alpha: 0.20);
      case NoteStatus.pending:
        return const Color(0xFF0A84FF).withValues(alpha: 0.22);
      case NoteStatus.overdue:
        return const Color(0xFFFF453A).withValues(alpha: 0.22);
      case NoteStatus.verifying:
        return const Color(0xFFFF9F0A).withValues(alpha: 0.22);
    }
  }

  IconData get icon {
    switch (this) {
      case NoteStatus.paid:
        return CupertinoIcons.checkmark_alt_circle_fill;
      case NoteStatus.pending:
        return CupertinoIcons.clock_fill;
      case NoteStatus.overdue:
        return CupertinoIcons.exclamationmark_triangle_fill;
      case NoteStatus.verifying:
        return CupertinoIcons.timelapse;
    }
  }
}

class SalesAdvisor {
  final String id;
  final String name;
  final String roleTitle;
  final String phone;
  final String photoUrl;
  final DateTime photoUpdatedAt;

  const SalesAdvisor({
    required this.id,
    required this.name,
    required this.roleTitle,
    required this.phone,
    required this.photoUrl,
    required this.photoUpdatedAt,
  });

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  SalesAdvisor copyWith({
    String? id,
    String? name,
    String? roleTitle,
    String? phone,
    String? photoUrl,
    DateTime? photoUpdatedAt,
  }) {
    return SalesAdvisor(
      id: id ?? this.id,
      name: name ?? this.name,
      roleTitle: roleTitle ?? this.roleTitle,
      phone: phone ?? this.phone,
      photoUrl: photoUrl ?? this.photoUrl,
      photoUpdatedAt: photoUpdatedAt ?? this.photoUpdatedAt,
    );
  }
}

class Customer {
  final double downPaymentAmount;
  final bool isDemo;
  final String id;
  final String name;
  final String tcOrTaxNo;
  final String phone;
  final String email;
  final String address;
  final String contractNo;
  final String assignedAdvisorId;
  final String? projectName;
  final String? unitLabel;
  final String? projectStatus;
  final String contractStatus;
  final String? folderId;
  final String? folderName;
  final String? contractDocumentPath;
  final String? contractDocumentName;
  final bool isPendingContractRecord;
  final Map<String, String> foldersByOwner;

  const Customer({
    this.downPaymentAmount = 0,
    this.isDemo = false,
    required this.id,
    required this.name,
    required this.tcOrTaxNo,
    required this.phone,
    required this.email,
    required this.address,
    required this.contractNo,
    this.assignedAdvisorId = '',
    this.projectName,
    this.unitLabel,
    this.projectStatus,
    this.contractStatus = 'approved',
    this.folderId,
    this.folderName,
    this.contractDocumentPath,
    this.contractDocumentName,
    this.isPendingContractRecord = false,
    this.foldersByOwner = const {},
  });

  bool get contractPending => contractStatus != 'approved';

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  String get projectHeroImageAsset {
    final title = (projectName ?? '').toLowerCase();
    return title.contains('yenişehir') || title.contains('yenisehir')
        ? 'assets/images/yenisehirforweb.jpeg'
        : projectImageAsset;
  }

  String get projectImageAsset {
    final title = (projectName ?? '').toLowerCase();
    if (title.contains('asel') && title.contains('4'))
      return 'assets/images/vitrin-asel4-1.jpg';
    if (title.contains('asel') && title.contains('3'))
      return 'assets/images/vitrin-asel3-1.jpg';
    if (title.contains('asel')) return 'assets/images/vitrin-asel-1.jpg';
    if (title.contains('yenişehir') || title.contains('yenisehir'))
      return 'assets/images/vitrin-yenisehir-1.jpg';
    if (title.contains('almina')) return 'assets/images/vitrin-almina-1.jpg';
    return 'assets/images/demirturk-emblem-dark.png';
  }

  String get projectTitle {
    if (contractNo.trim().isEmpty) return 'Henüz sözleşmeniz atanmadı';
    if (projectName?.trim().isNotEmpty == true) return projectName!.trim();
    return 'Proje bilgisi bekleniyor';
  }

  String get unitSubtitle {
    if (contractNo.trim().isEmpty) return '';
    if (unitLabel?.trim().isNotEmpty == true) return unitLabel!.trim();
    return '';
  }
}

class PromissoryNote {
  final String? crmPlanId;
  final double? crmPaidAmount;
  final String id;
  final String customerId;
  final String senetNo;
  final int installmentIndex;
  final int totalInstallments;
  final double amount;
  final DateTime dueDate;
  final DateTime? paidDate;
  final NoteStatus status;
  final String description;
  final String? receiptFileName;
  final String? receiptNote;
  final DateTime? submittedAt;
  final String? paymentMethod;
  final String? rejectionReason;
  final String? receiptObjectPath;

  const PromissoryNote({
    this.crmPlanId,
    this.crmPaidAmount,
    required this.id,
    required this.customerId,
    required this.senetNo,
    required this.installmentIndex,
    required this.totalInstallments,
    required this.amount,
    required this.dueDate,
    this.paidDate,
    required this.status,
    required this.description,
    this.receiptFileName,
    this.receiptNote,
    this.submittedAt,
    this.paymentMethod,
    this.rejectionReason,
    this.receiptObjectPath,
  });

  PromissoryNote copyWith({
    NoteStatus? status,
    DateTime? paidDate,
    String? receiptFileName,
    String? receiptNote,
    DateTime? submittedAt,
    String? paymentMethod,
    String? rejectionReason,
    String? receiptObjectPath,
  }) {
    return PromissoryNote(
      crmPlanId: crmPlanId,
      crmPaidAmount: crmPaidAmount,
      id: id,
      customerId: customerId,
      senetNo: senetNo,
      installmentIndex: installmentIndex,
      totalInstallments: totalInstallments,
      amount: amount,
      dueDate: dueDate,
      paidDate: paidDate ?? this.paidDate,
      status: status ?? this.status,
      description: description,
      receiptFileName: receiptFileName ?? this.receiptFileName,
      receiptNote: receiptNote ?? this.receiptNote,
      submittedAt: submittedAt ?? this.submittedAt,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      rejectionReason: rejectionReason,
      receiptObjectPath: receiptObjectPath ?? this.receiptObjectPath,
    );
  }

  double get paidAmount =>
      crmPaidAmount ?? (status == NoteStatus.paid ? amount : 0);
  double get remainingAmount => (amount - paidAmount).clamp(0.0, amount);
  bool get isPartiallyPaid => paidAmount > 0 && remainingAmount > 0;
}

class BankAccount {
  final String bankName;
  final String accountHolder;
  final String iban;
  final String branchName;
  final Color brandColor;

  const BankAccount({
    required this.bankName,
    required this.accountHolder,
    required this.iban,
    required this.branchName,
    required this.brandColor,
  });
}

class ChatMessage {
  final String id;
  final bool isFromAdmin;
  final String senderName;
  final String text;
  final DateTime timestamp;
  final String? attachmentName;

  const ChatMessage({
    required this.id,
    required this.isFromAdmin,
    required this.senderName,
    required this.text,
    required this.timestamp,
    this.attachmentName,
  });
}

class SupportTicket {
  final String id;
  final String customerId;
  final String subject;
  final String category;
  final String channel; // 'advisor' | 'finance' | 'general'
  final String? relatedSenetNo;
  final bool isResolved;
  final bool isEndedByCustomer;
  final DateTime updatedAt;
  final List<ChatMessage> messages;

  const SupportTicket({
    required this.id,
    required this.customerId,
    required this.subject,
    required this.category,
    this.channel = 'general',
    this.relatedSenetNo,
    required this.isResolved,
    this.isEndedByCustomer = false,
    required this.updatedAt,
    required this.messages,
  });

  SupportTicket copyWith({
    bool? isResolved,
    bool? isEndedByCustomer,
    DateTime? updatedAt,
    List<ChatMessage>? messages,
  }) {
    return SupportTicket(
      id: id,
      customerId: customerId,
      subject: subject,
      category: category,
      channel: channel,
      relatedSenetNo: relatedSenetNo,
      isResolved: isResolved ?? this.isResolved,
      isEndedByCustomer: isEndedByCustomer ?? this.isEndedByCustomer,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }
}

class AppNotification {
  final String id;
  final String customerId;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool isRead;
  final String type; // 'overdue', 'approved', 'message', 'reminder'

  /// The chat a message notification belongs to.
  final String? ticketId;

  const AppNotification({
    required this.id,
    required this.customerId,
    required this.title,
    required this.body,
    required this.createdAt,
    this.isRead = false,
    required this.type,
    this.ticketId,
  });

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      customerId: customerId,
      title: title,
      body: body,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      type: type,
      ticketId: ticketId,
    );
  }
}

String formatCurrency(double amount) {
  final cents = (amount.abs() * 100).round();
  final intPart = cents ~/ 100;
  final decPart = cents % 100;
  final str = intPart.toString();
  final buffer = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(str[i]);
  }
  return '${amount < 0 ? '-' : ''}${buffer.toString()},${decPart.toString().padLeft(2, '0')} ₺';
}

/// Whole-lira summaries without silently discarding a real fractional balance.
String formatBalanceCurrency(double amount) {
  final formatted = formatCurrency(amount);
  return formatted.endsWith(',00 ₺')
      ? formatted.replaceFirst(',00 ₺', ' ₺')
      : formatted;
}

String formatDate(DateTime date) {
  const months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String formatShortDate(DateTime date) {
  return '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
}

String formatCompactCurrency(double amount) {
  amount = (amount * 100).round() / 100;
  if (amount >= 1000000) {
    final val = amount / 1000000;
    final formatted = val == val.roundToDouble()
        ? val.toInt().toString()
        : val.toStringAsFixed(1).replaceAll('.', ',');
    return '₺${formatted}M';
  }
  if (amount >= 1000) {
    final val = amount / 1000;
    final formatted = val == val.roundToDouble()
        ? val.toInt().toString()
        : val.toStringAsFixed(1).replaceAll('.', ',');
    return '₺${formatted}B';
  }
  return '₺${amount.toInt()}';
}
