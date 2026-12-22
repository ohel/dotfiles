#!/usr/bin/sh
# Given a directory of images ($2, images_dir):
# 1. create a blend of two random images with a certain transparency step (step_percentage) using ImageMagick and a temporary directory ($3, tmp_dir)
# 2. fade the desktop background using feh with a specified millisecond interval (blend_interval_ms) during transition
# 3. wait for some time ($1, change_interval_s)
# 4. repeat, starting the next blend with the current desktop background from last round
# If ~/.themes/background is a symbolic link to background image, it is updated as well after blending.
# If ~/.themes/background2 exists and monitor count is > 1, it is used as second argument for feh, so the second monitor will have a static image. Note that this requires the Xinerama API support compiled in feh.
# For a transparent panel and to avoid burn-in, a fade to black gradient at the bottom is applied by default. The gradient starting poing (gradient_start_point_percentage) and linearity (gradient_power) can be tweaked. The gradient can also be disabled ($4, disable_gradient).

scriptname=$(basename $0)
existing_scripts=$(ps -ef | grep "/usr/bin/sh .*$scriptname$" | grep -v grep | wc -l)
[ $existing_scripts -gt 2 ] && echo "Background blender already running." && exit 1

change_interval_s=${1:-1800}
images_dir=${2:-~/.themes/backgrounds}
tmp_dir=${3:-~/.cache/background_blender}
disable_gradient=${4:-0}

step_percentage=2
blend_interval_ms=50

# At what screen percentage on y-axis should the bottom gradient begin.
gradient_start_point_percentage=85
# Controls the gradient curve. Higher values keep the image brighter for longer and make the fade accelerate towards the bottom. A value of 1.0 equals linear gradient.
gradient_power=2.2
gradient_overlay=$tmp_dir/gradient_overlay.png

mkdir -p $tmp_dir
cd $tmp_dir

screen_resolution=$(xrandr | awk '/\*/ {print $1; exit}')
screen_width=$(echo "$screen_resolution" | cut -d 'x' -f 1)
screen_height=$(echo "$screen_resolution" | cut -d 'x' -f 2)

# Generate gradient.
if [ $disable_gradient -eq 0 ]
then
    # Calculate gradient dimensions and position.
    gradient_height=$(awk -v h="$screen_height" -v p="$gradient_start_point_percentage" \
        'BEGIN { printf "%d", h * (100-p) / 100 }')

    gradient_y=$(expr $screen_height - $gradient_height)

    magick -size "${screen_width}x${screen_height}" xc:none \
        \( -size "${screen_width}x${gradient_height}" gradient:none-black \
           -channel A -evaluate pow "$gradient_power" +channel \) \
        -geometry "+0+${gradient_y}" \
        -compose over -composite \
        -depth 16 \
        $gradient_overlay
else
    [ -e $gradient_overlay ] && rm $gradient_overlay
fi

# Initial images.
count=$(ls $images_dir/ | wc -l)
initial_image=$(ls $images_dir/ | head -n $(shuf -i 1-$count -n 1) | tail -n 1)
next_image=$(ls $images_dir/ | head -n $(shuf -i 1-$count -n 1) | tail -n 1)

gradient_params=""
[ -e $gradient_overlay ] && gradient_params="$gradient_overlay -compose over -composite "
magick -quality 05 $images_dir/$initial_image \
    -resize "${screen_width}x${screen_height}^" \
    -gravity center \
    -extent "${screen_width}x${screen_height}" \
    $gradient_params \
    blend_100.png

# Update symlink if one exists. Not used for this script.
[ -L ~/.themes/background ] && rm ~/.themes/background && ln -s $images_dir/$initial_image ~/.themes/background

monitor_count=$(xrandr --listmonitors | grep Monitors: | grep -o "[0-9]*")
secondary_background="" && [ $monitor_count -gt 1 ] && [ -e ~/.themes/background2 ] && secondary_background=~/.themes/background2

feh --no-fehbg --bg-fill blend_100.png $secondary_background

while [ 1 ]
do
    # Create fading images.
    # The previous image is used as the starting point for the next sequence.
    # The next image is cropped to screen size and the possible overlay gradient is applied.
    cp blend_100.png blend_0.png
    magick -quality 05 $images_dir/$next_image \
        -resize "${screen_width}x${screen_height}^" \
        -gravity center \
        -extent "${screen_width}x${screen_height}" \
        $gradient_params \
        blend_100.png

    percentage=0
    while [ $percentage -le 100 ]
    do
        p_a=$(expr 100 - $percentage)
        p_b=$percentage
        percentage=$(expr $percentage + $step_percentage)
        [ $percentage -gt 100 ] && percentage=100
        [ $p_a -eq 100 ] && continue
        [ $p_b -eq 100 ] && break

        magick blend_0.png blend_100.png \
            -define compose:args=$p_b,$p_a \
            -compose blend -composite \
            blend_$p_b.jpg
    done

    sleep $change_interval_s

    monitor_count=$(xrandr --listmonitors | grep Monitors: | grep -o "[0-9]*")
    secondary_background="" && [ $monitor_count -gt 1 ] && [ -e ~/.themes/background2 ] && secondary_background=~/.themes/background2

    # Fade images.
    percentage=0
    while [ $percentage -le 100 ]
    do
        time1=$(date +%s%N | cut -b1-13)
        [ -e blend_$percentage.??? ] && feh --no-fehbg --bg-fill blend_$percentage.??? $secondary_background
        time2=$(date +%s%N | cut -b1-13)
        time_diff=$(expr $time2 - $time1)
        time_wait=$(expr $blend_interval_ms - $time_diff)
        [ $time_wait -gt 0 ] && sleep $(awk -v time=$time_wait 'BEGIN { printf "%.3f", time/1000 }')
        percentage=$(expr $percentage + $step_percentage)
    done

    count=$(ls $images_dir/ | wc -l)
    next_image=$(ls $images_dir/ | head -n $(shuf -i 1-$count -n 1) | tail -n 1)

    # Update symlink if one exists. Not used for this script.
    [ -L ~/.themes/background ] && rm ~/.themes/background && ln -s $images_dir/$next_image ~/.themes/background

done
