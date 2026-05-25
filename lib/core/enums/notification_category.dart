/// Whether a notification is for work or personal life.
enum NotificationCategory {
  work,
  personal,
}

extension NotificationCategoryX on NotificationCategory {
  String get displayLabel => switch (this) {
        NotificationCategory.work => 'Work',
        NotificationCategory.personal => 'Personal',
      };
}
