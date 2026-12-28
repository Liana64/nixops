# @desc: d2 without the bundled playwright browsers (only PNG/PDF export needs them)
pkgs: pkgs.d2.override {playwright-driver.browsers = null;}
