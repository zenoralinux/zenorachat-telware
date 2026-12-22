import 'package:telware_cross_platform/core/services/zenora_upload_policy.dart';

const VERIFICATION_LENGTH = 6;
const VERIFICATION_CODE_EXPIRATION_TIME = 10 * 60; // in seconds
const MAX_SELECTED_FILES = 10; // files, images, videos
const MAX_FILE_SIZE = ZenoraUploadLimitPolicy.maxSingleFileBytes; // API hard ceiling; the active admin limit is checked by upload_chunk.php.