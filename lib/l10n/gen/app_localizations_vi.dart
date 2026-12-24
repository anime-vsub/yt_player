// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class YtPlayerLocalizationsVi extends YtPlayerLocalizations {
  YtPlayerLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get actionRetry => 'Thử lại';

  @override
  String get actionBack => 'Quay lại';

  @override
  String get actionClose => 'Đóng';

  @override
  String get actionSave => 'Lưu';

  @override
  String get actionCopyLink => 'Sao chép liên kết';

  @override
  String get stateErrorTitle => 'Không tải được dữ liệu';

  @override
  String get stateErrorGeneric => 'Đã có lỗi xảy ra. Vui lòng thử lại.';

  @override
  String get apiErrorNetwork =>
      'Không có kết nối mạng. Kiểm tra Wi-Fi rồi thử lại.';

  @override
  String get apiErrorTimeout => 'Máy chủ phản hồi quá lâu. Thử lại nhé.';

  @override
  String get apiErrorRateLimited =>
      'Bạn thao tác hơi nhanh. Đợi vài giây rồi thử lại.';

  @override
  String get apiErrorHttp => 'Nguồn phim trả về lỗi. Thử lại sau.';

  @override
  String get apiErrorParse =>
      'Dữ liệu phim không đọc được (nguồn có thể đã đổi).';

  @override
  String get apiErrorNoStream => 'Tập này chưa có nguồn phát.';

  @override
  String get apiErrorUnsupported => 'Nguồn phim không hỗ trợ tính năng này.';

  @override
  String get apiErrorNotFound => 'Nội dung này không còn trên nguồn phim.';

  @override
  String get apiErrorInternal => 'Có lỗi nội bộ. Thử lại giúp mình nhé.';

  @override
  String apiErrorUnknownSource(String id) {
    return 'Không tìm thấy nguồn phim `$id`.';
  }

  @override
  String get apiErrorMissingHelper =>
      'Chưa có yt-dlp nên không phát được YouTube. Cài bằng \"pip install -U yt-dlp\" hoặc đặt biến ANI_DUB_YTDL trỏ tới tệp thực thi.';

  @override
  String get apiErrorUnknown => 'Đã có lỗi xảy ra. Vui lòng thử lại.';

  @override
  String get playerErrorYoutubeBridge => 'Chưa nối được bộ tách luồng YouTube.';

  @override
  String playerErrorOpenSource(String detail) {
    return 'Không mở được nguồn phát: $detail';
  }

  @override
  String playerErrorDub(String detail) {
    return 'Không tải được audio lồng tiếng: $detail';
  }

  @override
  String playerErrorQuality(String detail) {
    return 'Không đổi được chất lượng phát: $detail';
  }

  @override
  String get playerErrorSubtitleBridge => 'Chưa nối được bộ tải phụ đề.';

  @override
  String get playerErrorSubtitleEmpty =>
      'Tệp phụ đề trống hoặc không đọc được.';

  @override
  String get playerErrorEpisodeUnavailable => 'Tập này không còn khả dụng.';

  @override
  String get playerErrorYoutubeInit =>
      'Không khởi tạo được trình phát YouTube.';

  @override
  String playerErrorYoutubeRejected(String code) {
    return 'YouTube từ chối phát (mã $code).';
  }

  @override
  String playerErrorYoutubeError(String detail) {
    return 'Lỗi phát YouTube: $detail';
  }

  @override
  String get playerBrightness => 'Độ sáng';

  @override
  String get playerVolume => 'Âm lượng';

  @override
  String get playerPlay => 'Phát';

  @override
  String get playerPause => 'Tạm dừng';

  @override
  String get playerPlayPauseTooltip => 'Phát/Tạm dừng (K)';

  @override
  String get playerMuteTooltip => 'Tắt/bật tiếng (M)';

  @override
  String get playerSubtitlesOnTooltip => 'Tắt phụ đề (C)';

  @override
  String get playerSubtitlesOffTooltip => 'Bật phụ đề (C)';

  @override
  String get playerAutoplayOnTooltip => 'Tắt tự động phát';

  @override
  String get playerAutoplayOffTooltip => 'Bật tự động phát';

  @override
  String get playerSkipIntro => 'Phần mở đầu';

  @override
  String get playerSkipOutro => 'Phần kết';

  @override
  String get playerSkipPrompt => 'Bỏ qua đoạn này?';

  @override
  String get playerSkipAction => 'Bỏ qua';

  @override
  String get playerSkipDismiss => 'Đóng';

  @override
  String get playerSettingsTooltip => 'Cài đặt';

  @override
  String get playerEpisodesTooltip => 'Danh sách tập';

  @override
  String get playerFullscreenTooltip => 'Toàn màn hình (F)';

  @override
  String get playerExitFullscreenTooltip => 'Thoát toàn màn hình (F)';

  @override
  String get playerDubOnTooltip => 'Tắt lồng tiếng';

  @override
  String get playerDubOffTooltip => 'Bật lồng tiếng';

  @override
  String get playerDubOffsetTooltip => 'Chỉnh lệch lồng tiếng';

  @override
  String get playerDubActive => 'Lồng tiếng';

  @override
  String get playerAudioOriginal => 'Audio gốc';

  @override
  String get playerDubOffsetTitle => 'Độ lệch lồng tiếng';

  @override
  String get playerDubOffsetHelp =>
      'Dương: audio lồng tiếng trễ hơn video. Lưu riêng cho từng tập.';

  @override
  String get playerCinemaMode => 'Chế độ điện ảnh';

  @override
  String get playerSettingsTitle => 'Cài đặt';

  @override
  String get playerQualityTitle => 'Chất lượng';

  @override
  String get playerSpeedTitle => 'Tốc độ phát';

  @override
  String get playerSubtitlesTitle => 'Phụ đề';

  @override
  String get playerAuto => 'Tự động';

  @override
  String get playerHighest => 'Cao nhất';

  @override
  String get playerOff => 'Tắt';

  @override
  String get playerNormalSpeed => 'Chuẩn';

  @override
  String get playerLoading => 'Đang tải…';

  @override
  String get playerLoadingSubtitles => 'Đang tải phụ đề…';

  @override
  String get playerSourceTooltip => 'Nguồn phát';

  @override
  String get playerSubtitleTrackAuto => 'Tự động';

  @override
  String get playerSubtitlesOptions => 'Tùy chọn';

  @override
  String get playerCaptionStyleTitle => 'Kiểu phụ đề';

  @override
  String get playerCaptionFontSize => 'Cỡ chữ';

  @override
  String get playerCaptionFontFamily => 'Họ phông chữ';

  @override
  String get playerCaptionTextColor => 'Màu phông chữ';

  @override
  String get playerCaptionBackgroundOpacity => 'Độ mờ nền';

  @override
  String get playerCaptionEdgeStyle => 'Kiểu viền ký tự';

  @override
  String get playerCaptionFontSans => 'Không chân cân đối';

  @override
  String get playerCaptionFontSerif => 'Có chân';

  @override
  String get playerCaptionFontMono => 'Không chân đơn cách';

  @override
  String get playerCaptionColorWhite => 'Trắng';

  @override
  String get playerCaptionColorYellow => 'Vàng';

  @override
  String get playerCaptionColorGreen => 'Xanh lục';

  @override
  String get playerCaptionColorCyan => 'Xanh lơ';

  @override
  String get playerCaptionColorBlue => 'Màu lam';

  @override
  String get playerCaptionColorRed => 'Đỏ';

  @override
  String get playerCaptionEdgeNone => 'Không';

  @override
  String get playerCaptionEdgeOutline => 'Đường viền';

  @override
  String get playerCaptionEdgeShadow => 'Bóng đổ';

  @override
  String get playerCaptionEdgeRaised => 'Tăng';

  @override
  String get playerCaptionFontMonoSerif => 'Có chân đơn cách';

  @override
  String get playerCaptionFontCasual => 'Tự nhiên';

  @override
  String get playerCaptionFontSmallCaps => 'Chữ in nhỏ';

  @override
  String get playerCaptionFontOpacity => 'Độ mờ phông chữ';

  @override
  String get playerCaptionBackgroundColor => 'Màu nền';

  @override
  String get playerCaptionWindowColor => 'Màu cửa sổ';

  @override
  String get playerCaptionWindowOpacity => 'Độ mờ cửa sổ';

  @override
  String get playerCaptionColorMagenta => 'Đỏ tía';

  @override
  String get playerCaptionColorBlack => 'Đen';

  @override
  String get playerCaptionEdgeDepressed => 'Chìm';

  @override
  String get playerCaptionReset => 'Đặt lại';

  @override
  String drawerPlaylistProgress(int current, int total) {
    return 'Danh sách tập · $current/$total';
  }

  @override
  String drawerPlaylistTotal(int total) {
    return 'Danh sách tập · $total tập';
  }

  @override
  String drawerSourceCount(int count) {
    return '$count nguồn';
  }

  @override
  String get externalOnlyTitle => 'Nguồn này chỉ phát được trên trình duyệt';

  @override
  String get youtubeUnavailableTitle => 'Trình phát YouTube chưa sẵn sàng';

  @override
  String get youtubeUnavailableMessage =>
      'Thiếu yt-dlp hoặc bản dựng này không có webview. Cài yt-dlp (hoặc đặt ANI_DUB_YTDL) rồi thử lại.';

  @override
  String get youtubeOpenOnYoutube => 'Mở trên YouTube';

  @override
  String get playerCopiedSourceLink => 'Đã sao chép liên kết nguồn.';

  @override
  String playerTitleEpisodeCount(int number) {
    return 'Tập $number';
  }

  @override
  String get episodeSearchHint => 'Tìm theo số tập…';

  @override
  String get episodesEmpty => 'Season này chưa có tập nào';

  @override
  String get episodesEmptySearch => 'Không tìm thấy tập nào khớp với từ khóa';

  @override
  String get episodesLoadErrorTitle => 'Không thể tải danh sách tập';

  @override
  String seasonPickerTitle(int count) {
    return 'Chọn phần ($count)';
  }

  @override
  String get seasonFallbackFull => 'Toàn bộ mùa';

  @override
  String get cdSeasonList => 'Danh sách phần';

  @override
  String get cdSort => 'Sắp xếp';

  @override
  String get cdToggleView => 'Đổi kiểu hiển thị';

  @override
  String virtualSeasonTitle(String first, String last) {
    return 'Tập $first-$last';
  }

  @override
  String get episodesLoadErrorGeneric => 'Kiểm tra kết nối rồi thử lại.';

  @override
  String get seasonEpisodesUnavailable =>
      'Nguồn này không cung cấp danh sách tập cho các phần khác.';

  @override
  String get playerSeekPreviewHint => 'Kéo để chọn khung hình';
}
