//
//  ApiarySwiftUIView.swift
//  BeeKeeper
//
//  Created by Chaniel Ezzi on 9/8/23.
//

import SwiftUI

struct ApiarySwiftUIView: UIViewControllerRepresentable {
    typealias UIViewControllerType = ApiaryViewController
    
    func makeUIViewController(context: Context) -> ApiaryViewController {
        ApiaryViewController()
    }
    
    func updateUIViewController(_ nsViewController: ApiaryViewController, context: Context) {}
}
