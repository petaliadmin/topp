import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../domain/app_domain.dart';

extension AppDomainIcon on AppDomain {
  IconData get icon => switch (this) {
    AppDomain.elevage => Icons.pets,
    AppDomain.peche => Icons.sailing,
    AppDomain.famille => Icons.family_restroom,
    AppDomain.transport => Icons.local_shipping_outlined,
    AppDomain.agriculture => Icons.agriculture,
  };
}

/// Premier écran : l'utilisateur dit ce qu'il veut suivre, et l'application
/// s'adapte. Modifiable ensuite dans Réglages ([changing]).
class DomainPickerPage extends StatelessWidget {
  const DomainPickerPage({required this.store, this.changing = false, super.key});

  final AppStore store;
  final bool changing;

  Future<void> _choose(BuildContext context, AppDomain domain) async {
    await store.setDomain(domain);
    if (changing && context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: changing ? AppBar(title: const Text('Domaine')) : null,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, changing ? 8 : 28, 20, 24),
          children: [
            if (!changing) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(Icons.place, size: 32, color: scheme.onPrimary),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Que voulez-vous suivre ?',
                style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Topp s’adapte à votre activité. Vous pourrez changer dans '
                'Réglages.',
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
            ],
            for (final domain in AppDomain.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _DomainCard(
                  domain: domain,
                  selected: changing && store.domain == domain,
                  onTap: () => _choose(context, domain),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DomainCard extends StatelessWidget {
  const _DomainCard({
    required this.domain,
    required this.selected,
    required this.onTap,
  });

  final AppDomain domain;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(domain.icon, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: domain.label,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                        children: [
                          TextSpan(
                            text: '  ${domain.wolof}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(domain.tagline),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle : Icons.chevron_right,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
