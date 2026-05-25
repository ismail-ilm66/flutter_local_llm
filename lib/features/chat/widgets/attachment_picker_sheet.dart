import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/enums/input_type.dart';
import '../../../core/models/attachment_model.dart';
import '../../../shared/theme/app_theme.dart';

const _uuid = Uuid();

Future<Attachment?> showAttachmentPickerSheet(BuildContext context) {
  return showModalBottomSheet<Attachment>(
    context: context,
    backgroundColor: AppColors.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),
          _PickerTile(
            icon: Icons.photo_outlined,
            label: 'Photo from library',
            onTap: () async {
              final result = await _pickImage(ImageSource.gallery);
              if (ctx.mounted) Navigator.of(ctx).pop(result);
            },
          ),
          _PickerTile(
            icon: Icons.photo_camera_outlined,
            label: 'Take a photo',
            onTap: () async {
              final result = await _pickImage(ImageSource.camera);
              if (ctx.mounted) Navigator.of(ctx).pop(result);
            },
          ),
          _PickerTile(
            icon: Icons.picture_as_pdf_outlined,
            label: 'PDF document',
            onTap: () async {
              final result = await _pickPdf();
              if (ctx.mounted) Navigator.of(ctx).pop(result);
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<Attachment?> _pickImage(ImageSource source) async {
  final picker = ImagePicker();
  final file = await picker.pickImage(source: source, imageQuality: 85);
  if (file == null) return null;
  return Attachment(
    id: _uuid.v4(),
    type: InputType.photo,
    filePath: file.path,
  );
}

Future<Attachment?> _pickPdf() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  final path = result?.files.single.path;
  if (path == null) return null;
  return Attachment(
    id: _uuid.v4(),
    type: InputType.file,
    filePath: path,
  );
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.textPrimary),
            const SizedBox(width: 14),
            Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
