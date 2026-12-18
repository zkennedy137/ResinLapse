"""Desktop GUI (PySide6)."""

from __future__ import annotations

import os
import sys
from pathlib import Path
from PySide6.QtCore import Qt, QTimer
from PySide6.QtGui import QIcon, QImage, QPixmap
from PySide6.QtWidgets import (
    QApplication, QCheckBox, QComboBox, QDoubleSpinBox, QFileDialog, QFormLayout, QGroupBox,
    QHBoxLayout, QLabel, QLineEdit, QMainWindow, QMessageBox, QPushButton, QSizePolicy,
    QSpinBox, QTabWidget, QVBoxLayout, QWidget,
)

from . import APP_NAME
from .core import Core

RESOLUTIONS = [("Camera default", ""), ("640 × 480", "640x480"), ("1280 × 720 (HD)", "1280x720"),
               ("1920 × 1080 (Full HD)", "1920x1080"), ("3840 × 2160 (4K)", "3840x2160")]

# H.264 CRF: higher = smaller file, lower quality.
VIDEO_QUALITY = [("Best quality (largest file)", 18), ("High", 20), ("Balanced", 23),
                 ("Small file", 28), ("Smallest file", 32)]
VIDEO_SCALES = [("Original resolution", 0), ("1080p", 1080), ("720p", 720), ("480p", 480)]


class MainWindow(QMainWindow):
    def __init__(self, core: Core):
        super().__init__()
        self.core = core
        self.setWindowTitle(APP_NAME)
        self.resize(820, 720)
        self._last_seq = -1
        self._camera_sig = None

        tabs = QTabWidget()
        tabs.addTab(self._build_main_tab(), "Time Lapse")
        tabs.addTab(self._build_settings_tab(), "Settings")
        self.setCentralWidget(tabs)

        self.core.apply_web_settings()
        self._update_web_label()
        self._sync_cameras()

        self._preview_timer = QTimer(self, interval=66, timeout=self._update_preview)
        self._preview_timer.start()
        self._state_timer = QTimer(self, interval=300, timeout=self._update_state)
        self._state_timer.start()
        self._update_state()

    # ---- main tab --------------------------------------------------------------
    def _build_main_tab(self) -> QWidget:
        cfg = self.core.config
        page = QWidget()
        layout = QVBoxLayout(page)

        row = QHBoxLayout()
        row.addWidget(QLabel("Camera:"))
        self.camera_box = QComboBox()
        self.camera_box.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Fixed)
        self.camera_box.activated.connect(self._camera_chosen)
        row.addWidget(self.camera_box, 1)
        refresh = QPushButton("Refresh")
        refresh.setToolTip("Look for newly connected cameras")
        refresh.clicked.connect(self._refresh_cameras)
        row.addWidget(refresh)
        layout.addLayout(row)

        self.preview = QLabel("Starting camera…")
        self.preview.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.preview.setWordWrap(True)
        self.preview.setMinimumSize(320, 240)
        self.preview.setSizePolicy(QSizePolicy.Policy.Ignored, QSizePolicy.Policy.Ignored)
        self.preview.setStyleSheet("background: #111; color: #ccc; border-radius: 6px; padding: 12px;")
        layout.addWidget(self.preview, 1)

        form = QFormLayout()
        dir_row = QHBoxLayout()
        self.dir_edit = QLineEdit(cfg.get("output_dir"))
        self.dir_edit.editingFinished.connect(self._dir_edited)
        self.browse_btn = QPushButton("Browse…")
        self.browse_btn.clicked.connect(self._browse)
        dir_row.addWidget(self.dir_edit, 1)
        dir_row.addWidget(self.browse_btn)
        form.addRow("Save to:", dir_row)

        self.interval_spin = QDoubleSpinBox(decimals=1, minimum=0.2, maximum=86400.0, singleStep=1.0, suffix=" s")
        self.interval_spin.setValue(cfg.get("interval_seconds"))
        self.interval_spin.setToolTip("Time between captured images")
        self.interval_spin.valueChanged.connect(lambda v: cfg.update(interval_seconds=float(v)))
        form.addRow("Capture every:", self.interval_spin)

        self.fps_spin = QSpinBox(minimum=1, maximum=120, suffix=" fps")
        self.fps_spin.setValue(cfg.get("video_fps"))
        self.fps_spin.setToolTip("Playback speed of the finished video")
        self.fps_spin.valueChanged.connect(lambda v: cfg.update(video_fps=int(v)))
        form.addRow("Video frame rate:", self.fps_spin)
        layout.addLayout(form)

        self.start_btn = QPushButton("Start time lapse")
        self.start_btn.setMinimumHeight(36)
        self.start_btn.clicked.connect(self._start_stop)
        layout.addWidget(self.start_btn)

        self.status = QLabel("Ready.")
        self.status.setWordWrap(True)
        self.status.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        layout.addWidget(self.status)
        return page

    # ---- settings tab ----------------------------------------------------------
    def _build_settings_tab(self) -> QWidget:
        cfg = self.core.config
        page = QWidget()
        layout = QVBoxLayout(page)

        web = QGroupBox("Web UI")
        web_form = QFormLayout(web)
        self.web_check = QCheckBox("Enable web UI")
        self.web_check.setChecked(cfg.get("webui_enabled"))
        self.web_check.toggled.connect(self._web_changed)
        web_form.addRow(self.web_check)
        self.port_spin = QSpinBox(minimum=1, maximum=65535)
        self.port_spin.setValue(cfg.get("webui_port"))
        self.port_spin.editingFinished.connect(self._web_changed)
        web_form.addRow("Port:", self.port_spin)
        self.lan_check = QCheckBox("Allow other devices on my network to connect")
        self.lan_check.setToolTip("Off: only this computer can open the web UI.\n"
                                  "On: anyone on your network can view the camera and control the time lapse. There is no password.")
        self.lan_check.setChecked(cfg.get("webui_lan"))
        self.lan_check.toggled.connect(self._web_changed)
        web_form.addRow(self.lan_check)
        self.web_label = QLabel()
        self.web_label.setWordWrap(True)
        self.web_label.setOpenExternalLinks(True)
        web_form.addRow(self.web_label)
        layout.addWidget(web)

        cam = QGroupBox("Capture")
        cam_form = QFormLayout(cam)
        self.res_box = QComboBox()
        for label, value in RESOLUTIONS:
            self.res_box.addItem(label, value)
        self.res_box.setCurrentIndex(max(0, self.res_box.findData(cfg.get("resolution"))))
        self.res_box.setToolTip("The camera uses the closest size it supports.")
        self.res_box.activated.connect(self._resolution_chosen)
        cam_form.addRow("Resolution:", self.res_box)
        self.quality_spin = QSpinBox(minimum=50, maximum=100)
        self.quality_spin.setValue(cfg.get("jpeg_quality"))
        self.quality_spin.valueChanged.connect(lambda v: cfg.update(jpeg_quality=int(v)))
        cam_form.addRow("Image quality (JPEG):", self.quality_spin)
        layout.addWidget(cam)

        video = QGroupBox("Video file size")
        video_form = QFormLayout(video)
        self.crf_box = QComboBox()
        for label, value in VIDEO_QUALITY:
            self.crf_box.addItem(label, value)
        self.crf_box.setCurrentIndex(max(0, self.crf_box.findData(int(cfg.get("video_crf")))))
        self.crf_box.setToolTip("Higher compression makes a smaller file with slightly lower quality.")
        self.crf_box.activated.connect(lambda i: cfg.update(video_crf=int(self.crf_box.itemData(i))))
        video_form.addRow("Compression:", self.crf_box)

        self.scale_box = QComboBox()
        for label, value in VIDEO_SCALES:
            self.scale_box.addItem(label, value)
        self.scale_box.setCurrentIndex(max(0, self.scale_box.findData(int(cfg.get("video_max_height")))))
        self.scale_box.setToolTip("Scaling the video down is the biggest single way to shrink the file.")
        self.scale_box.activated.connect(lambda i: cfg.update(video_max_height=int(self.scale_box.itemData(i))))
        video_form.addRow("Downscale to:", self.scale_box)
        layout.addWidget(video)

        layout.addStretch(1)
        return page

    # ---- cameras ---------------------------------------------------------------
    def _sync_cameras(self) -> None:
        cams = self.core.cameras.cameras()
        current = self.core.cameras.current()
        sig = (tuple(cams), current.id if current else "")
        if sig == self._camera_sig:
            return
        self._camera_sig = sig
        self.camera_box.blockSignals(True)
        self.camera_box.clear()
        for c in cams:
            self.camera_box.addItem(c.name, c.id)
        if not cams:
            self.camera_box.addItem("No cameras found", "")
        elif current:
            self.camera_box.setCurrentIndex(max(0, self.camera_box.findData(current.id)))
        self.camera_box.blockSignals(False)

    def _refresh_cameras(self) -> None:
        cams = self.core.cameras.refresh()
        if cams and self.core.cameras.current() is None:
            self.core.select_camera(cams[0].id)
        self._sync_cameras()

    def _camera_chosen(self, index: int) -> None:
        camera_id = self.camera_box.itemData(index)
        if camera_id:
            self.core.select_camera(camera_id)

    def _resolution_chosen(self, index: int) -> None:
        value = self.res_box.itemData(index)
        self.core.config.update(resolution=value)
        self.core.cameras.set_resolution(value)

    # ---- output directory ------------------------------------------------------
    def _browse(self) -> None:
        chosen = QFileDialog.getExistingDirectory(self, "Choose where to save time lapses", self.dir_edit.text())
        if chosen:
            self.dir_edit.setText(chosen)
            self._dir_edited()

    def _dir_edited(self) -> None:
        text = self.dir_edit.text().strip()
        if text and text != self.core.config.get("output_dir"):
            self.core.config.update(output_dir=text)

    # ---- web UI ----------------------------------------------------------------
    def _web_changed(self, *_) -> None:
        self.core.config.update(webui_enabled=self.web_check.isChecked(), webui_port=self.port_spin.value(),
                                webui_lan=self.lan_check.isChecked())
        self.core.apply_web_settings()
        self._update_web_label()

    def _update_web_label(self) -> None:
        if self.core.web_error:
            self.web_label.setText(f"<span style='color:#c0392b'>{self.core.web_error}</span>")
        elif self.core.web:
            url = f"http://localhost:{self.core.web.port}"
            self.web_label.setText(f"Running at <a href='{url}'>{url}</a>")
        else:
            self.web_label.setText("The web UI is off.")

    # ---- start / stop ----------------------------------------------------------
    def _start_stop(self) -> None:
        if self.core.state()["phase"] == "capturing":
            self.core.stop()
        else:
            self._dir_edited()
            ok, message = self.core.start()
            if not ok:
                QMessageBox.warning(self, APP_NAME, message)
        self._update_state()

    def _update_state(self) -> None:
        state = self.core.state()
        phase = state["phase"]
        self.status.setText(state["message"])
        self.start_btn.setText({"idle": "Start time lapse", "capturing": "Stop and build video"}.get(phase, "Building video…"))
        self.start_btn.setEnabled(phase in ("idle", "capturing"))
        idle = phase == "idle"
        for w in (self.dir_edit, self.browse_btn, self.interval_spin, self.fps_spin):
            w.setEnabled(idle)
        self._sync_cameras()  # the web UI may have switched cameras

    def _update_preview(self) -> None:
        frame, seq = self.core.cameras.latest()
        if frame is None:
            if self._last_seq != -1 or not self.preview.pixmap() or self.preview.pixmap().isNull():
                self._last_seq = -1
                self.preview.setPixmap(QPixmap())
                if not self.core.cameras.cameras():
                    text = "No cameras found.\nConnect a camera and press Refresh."
                else:
                    text = self.core.cameras.error() or "Starting camera…"
                self.preview.setText(text)
            return
        if seq == self._last_seq:
            return
        self._last_seq = seq
        h, w = frame.shape[:2]
        image = QImage(frame.data, w, h, frame.strides[0], QImage.Format.Format_BGR888)
        self.preview.setPixmap(QPixmap.fromImage(image).scaled(
            self.preview.contentsRect().size(), Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation))

    def closeEvent(self, event) -> None:
        phase = self.core.state()["phase"]
        if phase == "capturing":
            answer = QMessageBox.question(
                self, APP_NAME, "A time lapse is recording.\n\nStop it, build the video, and quit?",
                QMessageBox.StandardButton.Yes | QMessageBox.StandardButton.Cancel)
            if answer != QMessageBox.StandardButton.Yes:
                event.ignore()
                return
        self._preview_timer.stop()
        self._state_timer.stop()
        if phase != "idle":
            self.status.setText("Finishing the video before quitting…")
            QApplication.setOverrideCursor(Qt.CursorShape.WaitCursor)
            QApplication.processEvents()
        self.core.shutdown()
        QApplication.restoreOverrideCursor()
        event.accept()


def _request_camera_permission(app: QApplication, window: MainWindow) -> None:
    """macOS shows its camera prompt only when asked; other platforms report Granted."""
    try:
        from PySide6.QtCore import QCameraPermission

        permission = QCameraPermission()
        if app.checkPermission(permission) == Qt.PermissionStatus.Undetermined:
            app.requestPermission(permission, window, lambda *_: window._refresh_cameras())
    except Exception:
        pass


def app_icon() -> QIcon:
    """The app icon, found both when run from source and inside a PyInstaller bundle."""
    base = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent))
    for name in ("resinlapse/assets/icon.png", "assets/icon.png"):
        p = base / name
        if p.exists():
            return QIcon(str(p))
    return QIcon()


def run(test_camera: bool = False) -> int:
    app = QApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    app.setWindowIcon(app_icon())
    core = Core(test_camera=test_camera)
    window = MainWindow(core)
    window.setWindowIcon(app_icon())
    window.show()
    if sys.platform == "darwin":
        _request_camera_permission(app, window)
    return app.exec()

