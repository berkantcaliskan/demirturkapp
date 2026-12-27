import 'package:flutter/material.dart';

import '../services/portal_repository.dart';
import 'file_viewer.dart';

class ContractDocumentButton extends StatelessWidget {
  const ContractDocumentButton({
    super.key,
    required this.repository,
    required this.customerId,
    this.pending = false,
    this.label = 'Sözleşmeyi gör',
  });

  final PortalRepository repository;
  final String customerId;
  final bool pending;
  final String label;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => openStoredFile(
      context,
      title: 'Sözleşme',
      load: () =>
          repository.downloadContractDocument(customerId, pending: pending),
    ),
    icon: const Icon(Icons.description_outlined),
    label: Text(label),
  );
}
