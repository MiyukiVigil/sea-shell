fn main() {
    println!("cargo:rustc-link-lib=gstreamer-1.0");
    println!("cargo:rustc-link-lib=gstapp-1.0");
    println!("cargo:rustc-link-lib=gstvideo-1.0");
    println!("cargo:rustc-link-lib=gobject-2.0");
    println!("cargo:rustc-link-lib=glib-2.0");
}
