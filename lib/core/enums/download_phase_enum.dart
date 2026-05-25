enum DownloadPhase {
  notStarted,
  downloading,
  paused,
  processing, // STT only: archive downloaded, extraction in progress
  completed,
  failed,
}
