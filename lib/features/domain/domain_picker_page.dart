import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/theme.dart';
import '../../core/topp_icons.dart';
import '../../data/app_store.dart';
import '../../domain/app_domain.dart';

extension AppDomainIcon on AppDomain {
  IconData get icon => switch (this) {
    AppDomain.elevage => ToppIcons.zebu,
    AppDomain.peche => ToppIcons.pirogue,
    AppDomain.famille => ToppIcons.famille,
    AppDomain.transport => ToppIcons.moto,
    AppDomain.agriculture => ToppIcons.mil,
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
              const Align(
                alignment: Alignment.centerLeft,
                child: ToppMark(size: 64),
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
    // Composant « Domaines » : choisi en aplat indigo, les autres en sable.
    final ink = selected ? scheme.onPrimary : scheme.onSurface;
    final muted = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Material(
      color: selected ? scheme.primary : scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToppRadius.l),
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
                  color: selected
                      ? scheme.onPrimary.withValues(alpha: 0.14)
                      : scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(ToppRadius.m),
                ),
                child: Icon(domain.icon, color: selected ? ink : scheme.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: domain.label,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                        children: [
                          TextSpan(
                            text: '  ${domain.wolof}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(domain.tagline, style: TextStyle(color: muted)),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.chevron_right_rounded,
                color: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
