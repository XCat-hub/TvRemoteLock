import 'package:flutter/material.dart';

import '../channel/channel_selector.dart';
import '../models/tv_models.dart';

/// Complete English (default) and Simplified Chinese localizations for TvRemoteLock.
/// All backend error codes are mapped here — raw backend `message` text is never shown directly.
class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = [
    Locale('en'),
    Locale('zh'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(const Locale('en'));
  }

  bool get isZh => locale.languageCode == 'zh';

  String _t(String en, String zh) => isZh ? zh : en;

  // Common
  String get appTitle => 'TvRemoteLock';
  String get ok => _t('OK', '确定');
  String get cancel => _t('Cancel', '取消');
  String get save => _t('Save', '保存');
  String get retry => _t('Retry', '重试');
  String get refresh => _t('Refresh', '刷新');
  String get loading => _t('Loading…', '加载中…');
  String get delete => _t('Delete', '删除');
  String get remove => _t('Remove', '移除');
  String get confirm => _t('Confirm', '确认');
  String get close => _t('Close', '关闭');
  String get language => _t('Language', '语言');
  String get languageSystem => _t('Follow system', '跟随系统');
  String get languageEnglish => 'English';
  String get languageChinese => '简体中文';

  // Channels
  String get channelLan => _t('LAN', '局域网');
  String get channelRemote => _t('Remote', '外网');
  String get channelOffline => _t('Offline', '离线');
  String get channelUnreachable => _t('Unreachable', '不可达');

  String channelLabel(TvChannelKind kind, {bool remoteOffline = false}) {
    if (kind == TvChannelKind.remote && remoteOffline) return channelOffline;
    return switch (kind) {
      TvChannelKind.lan => channelLan,
      TvChannelKind.remote => channelRemote,
      TvChannelKind.unreachable => channelUnreachable,
    };
  }

  // TV List Page
  String get tvListEmptyTitle => _t('No TVs added yet', '还没有添加电视');
  String get tvListEmptySubtitle => _t(
        'Discover a TV on your Wi-Fi network, enter its address manually, or sign in to sync bound TVs.',
        '可以在局域网内自动发现电视、手动输入地址连接，或登录账号同步已绑定的电视。',
      );
  String get addTv => _t('Add TV', '添加电视');
  String get account => _t('Account', '账号');
  String get statusLocked => _t('Locked', '已锁定');
  String get statusLockedManual => _t('Locked by parent', '家长已锁定');
  String get statusLockedQuota => _t('Time is up', '今日时长已用完');
  String get statusWarning => _t('Ending soon', '即将到时');
  String get statusUnlocked => _t('Unlocked', '未锁定');
  String get statusMasterOff => _t('Protection paused', '总开关已关闭');
  String get protectionWarningShort => _t('Protection inactive', '防护未生效');
  String get tapToInspect => _t('Tap to view status', '点击查看状态');

  // Add TV Page
  String get addTvTitle => _t('Add TV', '添加电视');
  String get sectionDiscovery => _t('Discover on Local Network', '局域网自动发现');
  String get sectionManual => _t('Connect by IP Address', '手动输入地址连接');
  String get sectionBindCode => _t('Bind with 6-Digit Code', '输入绑定码绑定到账号');
  String get scanning => _t('Scanning…', '正在扫描…');
  String get rescan => _t('Rescan', '重新扫描');
  String get noTvsDiscovered => _t(
        'No TVs found on your Wi-Fi yet. Make sure the TV app is running on the same network, or enter its IP address below.',
        '暂未在当前 Wi-Fi 下发现电视。请确认电视与手机在同一网络且电视端已启动，或在下方手动输入地址和端口。',
      );
  String get alreadyAdded => _t('Added', '已添加');
  String get hostLabel => _t('TV IP address or hostname', '电视 IP 地址或主机名');
  String get hostHint => '192.168.1.100';
  String get portLabel => _t('Port', '端口');
  String get connect => _t('Connect', '连接');
  String get invalidHostOrPort => _t(
        'Please enter a valid IP address/hostname and port (1–65535).',
        '请输入有效的 IP 地址/主机名和端口（1–65535）。',
      );
  String get bindCodeLabel => _t('6-digit bind code', '6 位绑定码');
  String get bindCodeHint => _t('Shown in TV Management > Remote Control', '在电视“管理 > 外网控制”中查看');
  String get bindTv => _t('Bind TV', '绑定电视');
  String get bindCodeInvalid =>
      _t('Please enter the 6-digit numeric bind code.', '请输入 6 位数字绑定码。');
  String get bindSuccess => _t('TV bound to your account.', '电视已成功绑定到当前账号。');
  String get bindSignInRequired => _t(
        'Sign in to your account to bind TVs for remote control outside your home Wi-Fi.',
        '登录后即可输入绑定码将电视绑定到账号，离家也能通过外网控制。',
      );
  String get goToAccount => _t('Go to Account', '前往账号页');
  String get manualProbeFailed => _t(
        'Could not reach a TvRemoteLock TV at that address. Check the IP, port, and Wi-Fi connection.',
        '无法连接到该地址的电视。请检查 IP、端口以及是否在同一局域网。',
      );

  // PIN Login Page
  String get pinLoginTitle => _t('Enter TV PIN', '输入电视 PIN');
  String get pinLoginSubtitle => _t(
        'Enter the 4–6 digit parent PIN configured on your TV to connect over LAN.',
        '请输入电视上设置的 4–6 位家长 PIN 码以建立局域网连接。',
      );
  String get pinLabel => _t('Parent PIN', '家长 PIN 码');
  String get pinValidationError =>
      _t('PIN must be 4 to 6 digits.', 'PIN 码必须为 4 到 6 位数字。');
  String get signInToTv => _t('Connect', '验证并连接');
  String pinLockedCountdown(int seconds) => _t(
        'Too many incorrect attempts. Try again in ${formatClockCountdown(seconds)}.',
        'PIN 连续输错次数过多，请在 ${formatClockCountdown(seconds)} 后重试。',
      );
  String get lanTokenExpiredNotice => _t(
        'Your local connection token expired or the TV PIN changed. Please enter the PIN again.',
        '局域网令牌已失效或电视 PIN 已修改，请重新输入 PIN。',
      );

  // TV Status Page
  String get statusTitle => _t('TV Status', '电视状态');
  String get protectionInactiveTitle =>
      _t('Lock protection is NOT active', '防护未生效');
  String get protectionInactiveBody => _t(
        'The accessibility service on the TV is off. Screen time is still counted, but the TV cannot lock automatically until protection is re-enabled on the TV.',
        '电视上的无障碍服务未运行。目前仍会计时，但到时后无法锁屏，请在电视端重新开启无障碍服务。',
      );
  String get clockSkewTitle => _t('TV clock appears inaccurate', '电视时间存在偏差');
  String clockSkewBody(int diffMinutes) => _t(
        'The TV clock differs from this phone by about $diffMinutes min. Daily reset and usage limits rely on the TV clock.',
        '电视时间与本机相差约 $diffMinutes 分钟，每日重置与限额以电视本地时间为准。',
      );
  String get tvUpgradeNotice => _t(
        'This TV is running an older protocol version. Update the TV app to unlock all features.',
        '电视端协议版本较低，部分功能可能不可用，建议升级 TV 端应用。',
      );
  String get appUpgradeNotice => _t(
        'This TV supports a newer protocol version. Update the mobile app for full compatibility.',
        '电视端协议版本较新，建议升级手机客户端以获得完整功能支持。',
      );
  String get masterSwitchOffNotice => _t(
        'Master switch is off. The TV will not lock, while daily usage is still recorded.',
        '总开关已关闭：电视不会锁定，但仍会继续统计每日观看时长。',
      );
  String get todayUsage => _t("Today's Usage", '今日用量');
  String get usedLabel => _t('Used', '已用');
  String get limitLabel => _t('Daily Limit', '今日限额');
  String get bonusLabel => _t('Bonus', '今日加时');
  String get remainingLabel => _t('Remaining', '剩余');
  String get unlimited => _t('Unlimited', '不限制');
  String get blocked => _t('Blocked', '禁止观看');
  String get quickBonusTitle => _t('Add Bonus Time', '快捷加时');
  String get customBonus => _t('Custom', '自定义');
  String get customBonusTitle => _t('Add Custom Bonus', '自定义加时');
  String get customBonusLabel => _t('Minutes (1–180)', '分钟数（1–180）');
  String get customBonusInvalid =>
      _t('Enter a whole number between 1 and 180.', '请输入 1 到 180 之间的整数。');
  String bonusAddedMessage(int minutes) =>
      _t('Added $minutes min bonus time.', '已加时 $minutes 分钟。');
  String get lockNow => _t('Lock Now', '立即锁定');
  String get unlockNow => _t('Unlock', '解除锁定');
  String get tvLockedSuccess => _t('TV locked.', '电视已锁定。');
  String get tvUnlockedSuccess => _t('TV unlocked.', '电视已解除锁定。');
  String get remoteOfflineTitle => _t('TV is currently offline', '电视当前不在线');
  String remoteOfflineBody(String? lastSeen) => lastSeen != null
      ? _t(
          'Showing the last reported status (last seen: $lastSeen). Controls are disabled until the TV reconnects.',
          '当前展示最后一次上报的状态（最后在线：$lastSeen）。电视重新上线前操作按钮不可用。',
        )
      : _t(
          'Controls are disabled until the TV reconnects to the relay server.',
          '电视未连接到中继服务，重新上线前操作按钮不可用。',
        );
  String get subscriptionRequiredTitle =>
      _t('Subscription required for remote control', '外网控制需要有效订阅');
  String get subscriptionRequiredBody => _t(
        'Local Wi-Fi control is always free. To control this TV remotely outside your home network, activate a subscription in your browser.',
        '同一局域网内控制永久免费。如需在外网远程控制电视，请前往浏览器开启订阅。',
      );
  String get subscribe => _t('Subscribe', '订阅');
  String get manageSubscription => _t('Manage Subscription', '管理订阅');
  String get unreachableTitle => _t('Cannot reach this TV', '无法连接到此电视');
  String unreachableReasonText(UnreachableReason? reason) {
    return switch (reason) {
      UnreachableReason.notSignedIn => _t(
          'Sign in to your account for remote access, or connect to the same Wi-Fi network.',
          '请登录账号以使用外网通道，或连接到电视所在的同一局域网。',
        ),
      UnreachableReason.lanNotReachable => _t(
          'TV was not found on your current Wi-Fi network, and it is not bound to a signed-in account.',
          '当前局域网内未能访问到该电视，且未绑定到已登录账号。',
        ),
      UnreachableReason.notBoundToAccount => _t(
          'This TV is not bound to your account yet, and is unreachable over LAN.',
          '此电视尚未绑定到当前账号，且当前局域网无法直连。',
        ),
      _ => _t(
          'Connect to the same Wi-Fi and enter the TV PIN, or bind this TV to your account.',
          '请连接至同一 Wi-Fi 后输入 PIN 登录，或将电视绑定到账号。',
        ),
    };
  }

  String get navRules => _t('Rules', '规则');
  String get navHistory => _t('History', '历史');
  String get navSettings => _t('Settings', '设置');

  // Rules Page
  String get rulesTitle => _t('Viewing Rules', '观看规则');
  String get masterSwitchTitle => _t('Enable screen time lock', '开启时长锁定总开关');
  String get masterSwitchSubtitle => _t(
        'When turned off, the TV will not lock automatically, but daily viewing time is still counted.',
        '关闭后电视将不再锁定，但仍会继续统计每日观看时长。',
      );
  String get quickPresetsTitle => _t('Quick Apply', '快捷统一设置');
  String get setWeekdays => _t('Set Weekdays (Mon–Fri)', '工作日统一设置');
  String get setWeekend => _t('Set Weekend (Sat–Sun)', '周末统一设置');
  String get dailyLimitsTitle => _t('Daily Limits', '每日限额');
  String get ruleModeLimit => _t('Daily time limit', '限制时长');
  String get ruleModeBlocked => _t('Block watching (0 min)', '禁止观看（0 分钟）');
  String get ruleModeUnlimited => _t('No limit', '不限制');
  String get minutesLabel => _t('Minutes (1–1440)', '分钟数（1–1440）');
  String get ruleMinutesInvalid =>
      _t('Enter a number between 1 and 1440.', '请输入 1 到 1440 之间的整数。');
  String get rulesSaved => _t('Rules saved.', '规则已保存。');
  String editDayTitle(int dayIndex) =>
      _t('Edit ${weekdayName(dayIndex)}', '设置${weekdayName(dayIndex)}限额');

  String weekdayName(int index) {
    const en = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const zh = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final clamped = index.clamp(0, 6);
    return isZh ? zh[clamped] : en[clamped];
  }

  // History Page
  String get historyTitle => _t('30-Day History', '最近 30 天用量');
  String get historyEmpty => _t('No viewing history yet.', '暂无历史用量记录。');
  String get historySummaryDays => _t('Days recorded', '记录天数');
  String get historySummaryAvg => _t('Daily average', '日均观看');
  String get historyChartTitle => _t('Daily Usage Trend', '每日用量趋势');

  // TV Settings Page
  String get tvSettingsTitle => _t('TV Settings', '电视设置');
  String get deviceInfoTitle => _t('Device Info', '设备信息');
  String get deviceIdLabel => _t('Device ID', '设备 ID');
  String get currentChannelLabel => _t('Current channel', '当前通道');
  String get lanAddressLabel => _t('Last LAN address', '局域网地址');
  String get accountBindingLabel => _t('Account binding', '账号绑定');
  String get boundStatus => _t('Bound to current account', '已绑定到当前账号');
  String get notBoundStatus => _t('Not bound', '未绑定');
  String get changePinTitle => _t('Change TV PIN', '修改电视 PIN');
  String get changePinLanOnly => _t(
        'Changing the TV PIN is only available when connected over your local network (LAN).',
        '修改 PIN 仅在局域网直连时可用。',
      );
  String get changePinWarning => _t(
        'Changing the PIN signs out all local devices. You will need to sign in again with the new PIN.',
        '修改 PIN 后所有局域网令牌将失效，随后需使用新 PIN 重新登录。',
      );
  String get oldPinLabel => _t('Current PIN', '旧 PIN');
  String get newPinLabel => _t('New PIN (4–6 digits)', '新 PIN（4–6 位数字）');
  String get confirmNewPinLabel => _t('Confirm new PIN', '确认新 PIN');
  String get pinMismatch => _t('New PINs do not match.', '两次输入的新 PIN 不一致。');
  String get changePinButton => _t('Update PIN', '确认修改 PIN');
  String get changePinSuccess =>
      _t('PIN updated. Please sign in with your new PIN.', 'PIN 修改成功，请使用新 PIN 重新登录。');
  String get unbindTitle => _t('Unbind from Account', '解绑账号');
  String get unbindSubtitle => _t(
        'Remove remote control access for this TV from your account.',
        '解除此电视与当前账号的绑定，将无法通过外网控制。',
      );
  String get unbindConfirmBody => _t(
        'Unbind this TV from your account? Local Wi-Fi control will still work if you have its PIN.',
        '确定要将此电视从账号解绑吗？如在同一局域网仍可通过 PIN 连接。',
      );
  String get unbindSuccess => _t('TV unbound from account.', '已解绑该电视。');
  String get removeLocalTitle => _t('Remove from This Phone', '从本地列表移除');
  String get removeLocalSubtitle => _t(
        'Removes this TV and its saved local token from this phone.',
        '将此电视及保存的局域网令牌从本机列表中移除。',
      );
  String get removeLocalConfirmBody => _t(
        'Remove this TV from your phone? You can add it again later.',
        '确定要从本机列表中移除此电视吗？之后可以随时重新添加。',
      );

  // Account Page
  String get accountTitle => _t('Account', '账号');
  String get signIn => _t('Sign In', '登录');
  String get register => _t('Create Account', '注册');
  String get emailLabel => _t('Email', '邮箱');
  String get passwordLabel => _t('Password', '密码');
  String get confirmPasswordLabel => _t('Confirm password', '确认密码');
  String get emailInvalid => _t('Please enter a valid email address.', '请输入有效的邮箱地址。');
  String get passwordTooShort =>
      _t('Password must be at least 8 characters.', '密码长度至少为 8 位。');
  String get passwordMismatch => _t('Passwords do not match.', '两次输入的密码不一致。');
  String get accountSignedInAs => _t('Signed in as', '当前登录账号');
  String get subscriptionTitle => _t('Remote Control Subscription', '外网控制订阅');
  String get subscriptionActive => _t('Active', '生效中');
  String get subscriptionInactive => _t('Not active', '未开通');
  String get subscriptionCancelScheduled =>
      _t('Cancellation scheduled at period end', '已预约在当前周期结束时取消');
  String get subscriptionPeriodEnd => _t('Current period ends', '当前周期结束时间');
  String get subscriptionBrowserNote => _t(
        'Subscription checkout and management open in your system browser.',
        '订阅与管理将在系统浏览器中打开。',
      );
  String get checkingSubscription =>
      _t('Refreshing subscription status…', '正在刷新订阅状态…');
  String get signOut => _t('Sign Out', '退出登录');
  String get signOutConfirm =>
      _t('Sign out of your account on this phone?', '确定要退出当前账号吗？');
  String get deleteAccount => _t('Delete Account', '删除账号');
  String get deleteAccountConfirmTitle =>
      _t('Delete Account Permanently?', '永久删除账号？');
  String get deleteAccountConfirmBody => _t(
        'This deletes your account and unbinds all TVs from remote control. This action cannot be undone.',
        '此操作将永久删除你的账号并解绑名下所有电视，且无法撤销。',
      );
  String get deleteAccountSecondConfirm => _t(
        'Please confirm again: permanently delete your account?',
        '请再次确认：是否永久删除你的账号及全部数据？',
      );
  String get deleteAccountSuccess => _t('Account deleted.', '账号已删除。');
  String get activeSubscriptionDeleteHint => _t(
        'You still have an active subscription. Please cancel it in "Manage Subscription" first before deleting your account.',
        '当前仍有生效中的订阅，请先点击“管理订阅”取消订阅后再删除账号。',
      );
  String get advancedSettings => _t('Advanced Settings', '高级设置');
  String get serverUrlLabel => _t('Server URL', '服务端地址');
  String get serverUrlHint => kDefaultServerBaseUrl;
  String get serverUrlSaved => _t('Server URL updated.', '服务端地址已保存。');
  String get serverUrlReset => _t('Reset to default', '恢复默认');
  String get serverUrlInvalid => _t(
        'Please enter a valid HTTPS server URL.',
        '请输入有效的 HTTPS 服务端地址。',
      );
  String get serverUrlSignOutNote => _t(
        'Sign out before changing the server URL.',
        '请先退出登录后再修改服务端地址。',
      );

  // Formatters
  String formatDurationSeconds(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final totalMinutes = safe ~/ 60;
    final secs = safe % 60;
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours > 0) {
      return isZh ? '$hours 小时 $mins 分钟' : '${hours}h ${mins}m';
    }
    if (totalMinutes > 0) {
      return isZh ? '$mins 分钟' : '${mins}m';
    }
    return isZh ? '$secs 秒' : '${secs}s';
  }

  String formatDurationMinutes(int minutes) {
    if (minutes <= 0) return blocked;
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    if (hours > 0 && mins > 0) {
      return isZh ? '$hours 小时 $mins 分钟' : '${hours}h ${mins}m';
    }
    if (hours > 0) {
      return isZh ? '$hours 小时' : '${hours}h';
    }
    return isZh ? '$mins 分钟' : '${mins}m';
  }

  String formatLimitMinutes(int? limitMinutes) {
    if (limitMinutes == null) return unlimited;
    if (limitMinutes <= 0) return blocked;
    return formatDurationMinutes(limitMinutes);
  }

  String formatClockCountdown(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final m = safe ~/ 60;
    final s = safe % 60;
    if (m > 0) {
      return isZh
          ? '$m 分 ${s.toString().padLeft(2, '0')} 秒'
          : '${m}m ${s.toString().padLeft(2, '0')}s';
    }
    return isZh ? '$s 秒' : '${s}s';
  }

  String formatTimestamp(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
    return formatDateTime(dt);
  }

  String formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String formatDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Maps every known protocol/server error code to a localized message.
  /// Raw backend `message` strings are intentionally ignored (docs 4.1).
  String errorMessage(Object error) {
    if (error is TvApiException) {
      return switch (error.errorCode) {
        'unauthorized' => _t(
            'Authentication failed. Please check your credentials or sign in again.',
            '认证失败，请检查密码/PIN 或重新登录。',
          ),
        'pin_locked' => error.retryAfterSeconds != null
            ? pinLockedCountdown(error.retryAfterSeconds!)
            : _t(
                'Too many wrong PIN attempts. Please wait 5 minutes before trying again.',
                'PIN 连续输错次数过多，请等待 5 分钟后再试。',
              ),
        'invalid_argument' => _t(
            'Invalid input. Please check the values and try again.',
            '参数格式不正确，请检查输入后重试。',
          ),
        'not_found' => _t(
            'The requested TV or resource was not found.',
            '未找到对应的电视或资源。',
          ),
        'subscription_required' => _t(
            'An active subscription is required for remote control.',
            '需要有效订阅才能使用外网远程控制。',
          ),
        'device_offline' => _t(
            'The TV is currently offline.',
            '电视当前不在线。',
          ),
        'timeout' => _t(
            'The TV did not respond in time. Please try again.',
            '电视响应超时，请稍后重试。',
          ),
        'rate_limited' => _t(
            'Too many requests. Please wait a moment and try again.',
            '操作过于频繁，请稍后再试。',
          ),
        'email_exists' => _t(
            'An account with this email already exists.',
            '该邮箱已注册，请直接登录或更换邮箱。',
          ),
        'active_subscription' => activeSubscriptionDeleteHint,
        'invalid_bind_code' => _t(
            'The bind code is invalid or expired. Request a new code on your TV.',
            '绑定码无效或已过期，请在电视端重新获取。',
          ),
        'already_bound' => _t(
            'This TV is already bound to another account. Unbind it on the TV first.',
            '该电视已绑定到其他账号，请先在电视端解绑。',
          ),
        'lan_only' => _t(
            'This action is only available on the local network (LAN).',
            '此操作仅在局域网直连时可用。',
          ),
        'browser_launch_failed' => _t(
            'Could not open the system browser. Please check your browser settings.',
            '无法打开系统浏览器，请检查浏览器设置。',
          ),
        'network_error' => _t(
            'Network connection failed. Check your Wi-Fi or internet connection.',
            '网络连接失败，请检查 Wi-Fi 或移动网络。',
          ),
        'invalid_response' => _t(
            'Received an unexpected response from the device or server.',
            '收到异常的响应数据，请稍后重试。',
          ),
        'unreachable' => _t(
            'TV is currently unreachable.',
            '当前无法连接到电视。',
          ),
        _ => _t(
            'Something went wrong. Please try again.',
            '请求失败，请稍后重试。',
          ),
      };
    }
    return _t(
      'Something went wrong. Please try again.',
      '操作失败，请稍后重试。',
    );
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'zh';

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) =>
      false;
}
