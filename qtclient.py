"""
Minimal Qt client: open a main window with a toolbar, show it, quit after a
short delay. Mimics what matplotlib's test_interactive_backend does with the
qtagg backend, without matplotlib.

Usage: python qtclient.py {PySide6,PyQt6}
"""
import importlib
import sys

binding = sys.argv[1]
QtWidgets = importlib.import_module(f"{binding}.QtWidgets")
QtCore = importlib.import_module(f"{binding}.QtCore")

app = QtWidgets.QApplication([])
win = QtWidgets.QMainWindow()
win.addToolBar("toolbar").addAction("action")
win.setCentralWidget(QtWidgets.QLabel("hello"))
win.show()
QtCore.QTimer.singleShot(500, app.quit)
app.exec()
print(f"{binding} client done")
