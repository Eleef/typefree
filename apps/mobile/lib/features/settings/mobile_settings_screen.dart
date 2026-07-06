import 'package:flutter/material.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/app/router.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/l10n/app_localizations.dart';

const _settingsGreen = Color(0xFF12B886);
const _settingsInk = Color(0xFF111827);
const _settingsMuted = Color(0xFF637A76);
const _settingsLine = Color(0xFFD8E7E2);

class MobileSettingsScreen extends StatefulWidget {
  const MobileSettingsScreen({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  State<MobileSettingsScreen> createState() => _MobileSettingsScreenState();
}

class _MobileSettingsScreenState extends State<MobileSettingsScreen> {
  late final SpeechSessionController _controller =
      widget.dependencies.speechSessionController;

  @override
  Widget build(BuildContext context) {
    _controller.updateLocale(Localizations.localeOf(context));
    return AnimatedBuilder(
      animation: Listenable.merge([
        _controller,
        widget.dependencies.localeController,
      ]),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final state = _controller.state;
        final trustedDesktop =
            state.bridgeConnection.pcName ?? l10n.noTrustedDesktop;
        final selectedLocale = widget.dependencies.localeController.value;

        return Scaffold(
          backgroundColor: const Color(0xFFF7FAF8),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    children: [
                      _SettingsTopBar(title: l10n.settingsTitle),
                      const SizedBox(height: 10),
                      _SettingsSection(
                        title: '通用',
                        children: [
                          _SettingsChoiceRow(
                            title: l10n.languageSectionTitle,
                            value: l10n.languageName(selectedLocale),
                            onTap: () => _showLanguageSheet(context, l10n),
                          ),
                          _SettingsSwitchRow(
                            title: l10n.reviewBeforeSendTitle,
                            subtitle: l10n.reviewBeforeSendSubtitle,
                            value: _controller.reviewBeforeSend,
                            onChanged: _controller.setReviewBeforeSend,
                          ),
                          _SettingsSwitchRow(
                            title: '可信桌面摘要',
                            subtitle: '显示桌面简短信息',
                            value: true,
                            onChanged: (_) {},
                          ),
                          _SettingsSwitchRow(
                            title: '自动恢复上次连接',
                            subtitle: '启动应用时自动连接上次可信桌面',
                            value:
                                state.bridgeConnection.status.name !=
                                'unpaired',
                            onChanged: (_) {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _SettingsSection(
                        title: '输入',
                        children: [
                          _SettingsChoiceRow(
                            title: '语音识别引擎',
                            value: state.modeLabel,
                            onTap: () {},
                          ),
                          _SettingsSwitchRow(
                            title: '候选态过滤',
                            subtitle: '仅发送稳定文本，不发送输入法候选态',
                            value: true,
                            onChanged: (_) {},
                          ),
                          _SettingsChoiceRow(
                            title: '最大同步长度',
                            value: '2000 字',
                            onTap: () {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _SettingsSection(
                        title: '关于',
                        children: [
                          _SettingsValueRow(
                            title: l10n.trustedDesktopTitle,
                            value: trustedDesktop,
                          ),
                          const _SettingsValueRow(title: '版本', value: '1.0.0'),
                          _SettingsChoiceRow(
                            title: '隐私政策',
                            value: '',
                            onTap: () {},
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: _SettingsPairingCta(
                    label: '进入配对',
                    onTap: () {
                      Navigator.of(context).pushNamed(AppRoutes.pairing);
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showLanguageSheet(BuildContext context, AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(l10n.languageChinese),
                  onTap: () {
                    widget.dependencies.localeController.setLocale(
                      const Locale('zh', 'CN'),
                    );
                    Navigator.of(context).pop();
                  },
                ),
                ListTile(
                  title: Text(l10n.languageEnglish),
                  onTap: () {
                    widget.dependencies.localeController.setLocale(
                      const Locale('en'),
                    );
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded, color: _settingsInk),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: _settingsInk,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 48),
      ],
    );
  }
}

class _SettingsPairingCta extends StatelessWidget {
  const _SettingsPairingCta({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _settingsGreen,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              color: Color(0x3312B886),
              blurRadius: 14,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.qr_code_scanner_rounded, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 5),
          child: Text(
            title,
            style: const TextStyle(
              color: _settingsMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _settingsLine),
            boxShadow: const [
              BoxShadow(
                color: Color(0x10000000),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i != children.length - 1)
                  const Divider(height: 1, indent: 16, endIndent: 16),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsChoiceRow extends StatelessWidget {
  const _SettingsChoiceRow({
    required this.title,
    required this.value,
    required this.onTap,
  });

  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -4),
      minVerticalPadding: 0,
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
      onTap: onTap,
      title: Text(
        title,
        style: const TextStyle(
          color: _settingsInk,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value.isNotEmpty)
            Text(
              value,
              style: const TextStyle(
                color: _settingsMuted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3A0)),
        ],
      ),
    );
  }
}

class _SettingsValueRow extends StatelessWidget {
  const _SettingsValueRow({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -4),
      minVerticalPadding: 0,
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
      title: Text(
        title,
        style: const TextStyle(
          color: _settingsInk,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _settingsMuted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -4),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
      title: Text(
        title,
        style: const TextStyle(
          color: _settingsInk,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: _settingsMuted, fontSize: 11),
      ),
      activeThumbColor: _settingsGreen,
      value: value,
      onChanged: onChanged,
    );
  }
}
