//! sea-files: the sea-shell file manager. One process, any number of windows.
mod handover;
mod resident;
mod duplicates;
mod archive;
mod batch_rename;
mod bookmarks;
mod core;
mod diff_compare;
mod exif_strip;
mod fm1;
mod folder_prefs;
mod git_status;
mod icons;
mod menu;
mod palette;
mod recent;
mod smart_folders;
mod stars;
mod tags;
mod terminal;
mod thumb_cache;
mod ops;
mod player;
mod prefs;
mod prefs_window;
mod preview;
mod previewer;
mod root;
mod theme;
mod trash;
mod window;

use gtk::{gio, glib, prelude::*};

fn main() -> glib::ExitCode {
    // The administrator helper. Decided before anything graphical starts, because this is the part
    // running as root and it has no business loading a toolkit.
    if std::env::args().nth(1).as_deref() == Some("--root-helper") {
        root::serve(std::io::stdin().lock(), std::io::stdout().lock());
        return glib::ExitCode::SUCCESS;
    }
    // Keep RSS lean: GTK4's default Vulkan/GL renderers pull in full Intel + NVIDIA driver stacks
    // (~150-200 MB of driver & shader arenas on hybrid GPUs), whereas Cairo renders a file manager
    // crisply at a fraction of the footprint. Respect explicit user overrides.
    if std::env::var_os("GSK_RENDERER").is_none() {
        unsafe { std::env::set_var("GSK_RENDERER", "cairo") };
    }
    if std::env::var_os("MALLOC_ARENA_MAX").is_none() {
        unsafe { std::env::set_var("MALLOC_ARENA_MAX", "2") };
    }
    if std::env::var_os("MALLOC_MMAP_THRESHOLD_").is_none() {
        unsafe { std::env::set_var("MALLOC_MMAP_THRESHOLD_", "65536") };
    }
    if std::env::var_os("MALLOC_TRIM_THRESHOLD_").is_none() {
        unsafe { std::env::set_var("MALLOC_TRIM_THRESHOLD_", "65536") };
    }
    let args: Vec<String> = std::env::args().collect();
    handover::try_delegate(&args);
    let new_window_flag = args.iter().any(|a| a == "--new-window");
    let gtk_args: Vec<String> = args
        .into_iter()
        .filter(|a| a != "--new-window" && a != "--new-instance")
        .collect();
    let app = gtk::Application::builder()
        .application_id("org.seashell.Files")
        .flags(gio::ApplicationFlags::HANDLES_OPEN)
        .build();
    app.connect_startup(|app| {
        glib::idle_add_local_once(|| window::clear_temp());
        theme::install();
        menu::publish(app);
        fm1::publish(app);
        handover::listen(app.clone());
        let new_window = gio::SimpleAction::new("new-window", None);
        let weak = app.downgrade();
        new_window.connect_activate(move |_, _| {
            if let Some(app) = weak.upgrade() {
                window::open(&app, None);
            }
        });
        app.add_action(&new_window);
        let quit = gio::SimpleAction::new("quit", None);
        let weak = app.downgrade();
        quit.connect_activate(move |_, _| {
            if let Some(app) = weak.upgrade() {
                resident::quit_for_good(&app);
            }
        });
        app.add_action(&quit);
    });
    app.connect_shutdown(|_| window::clear_temp());
    app.connect_activate(move |app| {
        if new_window_flag {
            window::open_or_reveal(app, None);
        } else {
            window::raise_or_open(app, None);
        }
    });
    app.connect_open(move |app, files, _| {
        for file in files {
            if new_window_flag {
                window::open_or_reveal(app, file.path());
            } else {
                window::raise_or_open(app, file.path());
            }
        }
    });
    app.run_with_args(&gtk_args)
}
