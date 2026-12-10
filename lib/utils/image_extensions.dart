/// Extensions the app treats as comic pages.
///
/// Every entry must also be recognised by `detectFileType` and decodable
/// through `decodeImageBytes`: a page that is listed but not decodable leaves
/// the reader with an empty image list.
const Set<String> imageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
  'jpe',
  'avif',
  'jxl',
  'bmp',
};
