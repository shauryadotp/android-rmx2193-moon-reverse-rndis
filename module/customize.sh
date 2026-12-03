[ "$(getprop ro.product.device)" = moon ] || abort "This module targets Realme Moon."
[ "$API" = 31 ] || abort "This module was built for Moon's Android 12 (API 31) ROM."
