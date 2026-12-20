import SwiftUI

struct WardrobeCamera: UIViewControllerRepresentable {
    let completion: (Result<Data?, PhotoProcessingError>) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (Result<Data?, PhotoProcessingError>) -> Void

        init(completion: @escaping (Result<Data?, PhotoProcessingError>) -> Void) { self.completion = completion }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(.success(nil)) }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let photo = info[.originalImage] as? UIImage,
                  let data = photo.jpegData(compressionQuality: 0.95) else {
                completion(.failure(.unreadable))
                return
            }
            completion(.success(data))
        }
    }
}
