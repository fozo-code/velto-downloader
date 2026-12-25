package main

import (
	"archive/zip"
	"bufio"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/lxn/walk"
	. "github.com/lxn/walk/declarative"
)

const appVersion = "1.0.0"
const releasesAPI = "https://api.github.com/repos/FOZO-code/velto-downloader/releases/latest"

var (
	mw        *walk.MainWindow
	urlEdit   *walk.LineEdit
	fmtBox    *walk.ComboBox
	statusLbl *walk.Label
	progress  *walk.ProgressBar
	goBtn     *walk.PushButton
	busy      bool
	lastFile  string
)

func exeDir() string {
	p, err := os.Executable()
	if err != nil {
		return "."
	}
	return filepath.Dir(p)
}

func downloadDir() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return exeDir()
	}
	dir := filepath.Join(home, "Downloads", "Velto")
	os.MkdirAll(dir, 0o755)
	return dir
}

func setStatus(s string) {
	mw.Synchronize(func() { statusLbl.SetText(s) })
}

func setProgress(p int) {
	mw.Synchronize(func() { progress.SetValue(p) })
}

func setBusy(b bool) {
	mw.Synchronize(func() {
		goBtn.SetEnabled(!b)
		busy = b
	})
}

func main() {
	if err := (MainWindow{
		AssignTo: &mw,
		Title:    "Velto Downloader " + appVersion,
		MinSize:  Size{Width: 460, Height: 400},
		Size:     Size{Width: 540, Height: 440},
		Layout:   VBox{},
		Children: []Widget{
			Label{Text: "الصق لينك الفيديو (يوتيوب، تيك توك، إنستجرام، فيسبوك، ريديت، ثريدز):"},
			LineEdit{AssignTo: &urlEdit, ReadOnly: false},
			Label{Text: "الصيغة:"},
			ComboBox{AssignTo: &fmtBox, Model: []string{"فيديو MP4", "صوت MP3"}, CurrentIndex: 0},
			PushButton{AssignTo: &goBtn, Text: "تحميل", OnClicked: onDownload},
			ProgressBar{AssignTo: &progress, MaxValue: 100},
			Label{AssignTo: &statusLbl, Text: "جاهز. التحميل بيحصل على جهازك، من غير سيرفر."},
			PushButton{Text: "فتح مجلد التنزيلات", OnClicked: func() {
				exec.Command("explorer", downloadDir()).Start()
			}},
			PushButton{Text: "التحميل من الحافظة", OnClicked: func() {
				if s, err := walk.Clipboard().Text(); err == nil && strings.HasPrefix(strings.TrimSpace(s), "http") {
					urlEdit.SetText(strings.TrimSpace(s))
					setStatus("جاهز للتحميل.")
				} else {
					setStatus("مفيش لينك في الحافظة.")
				}
			}},
		},
	}).Create(); err != nil {
		panic(err)
	}

	// verify bundled tools next to the exe
	go func() {
		missing := []string{}
		for _, f := range []string{"yt-dlp.exe", "ffmpeg.exe"} {
			if _, err := os.Stat(filepath.Join(exeDir(), f)); err != nil {
				missing = append(missing, f)
			}
		}
		if len(missing) > 0 {
			setStatus("ناقص: " + strings.Join(missing, ", ") + " — لازم يكونوا جنب البرنامج.")
		}
		checkUpdate(true)
	}()

	mw.Run()
}

func onDownload() {
	if busy {
		return
	}
	url := strings.TrimSpace(urlEdit.Text())
	if url == "" || !strings.HasPrefix(url, "http") {
		setStatus("حط لينك صحيح الأول.")
		return
	}
	format := "video"
	if fmtBox.CurrentIndex() == 1 {
		format = "mp3"
	}
	setBusy(true)
	setProgress(0)
	setStatus("جاري التحميل...")

	go func() {
		defer setBusy(false)
		ytdlp := filepath.Join(exeDir(), "yt-dlp.exe")
		ffmpeg := filepath.Join(exeDir(), "ffmpeg.exe")
		out := filepath.Join(downloadDir(), "%(title).80s.%(ext)s")

		args := []string{"--no-playlist", "--newline", "--no-part", "--no-mtime",
			"--socket-timeout", "20", "--retries", "2",
			"--ffmpeg-location", ffmpeg,
			"-o", out}
		if format == "mp3" {
			args = append(args, "-x", "--audio-format", "mp3", "--audio-quality", "0", "-f", "ba/b")
		} else {
			args = append(args, "-f", "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b", "--merge-output-format", "mp4")
		}
		args = append(args, "--", url)

		if err := runYtdlp(ytdlp, args); err != nil {
			setStatus("فشل: " + err.Error())
			return
		}
		setProgress(100)
		setStatus("تم التحميل في مجلد Velto جوه التنزيلات.")
	}()
}

var pctRe = regexp.MustCompile(`\[download\]\s+(\d{1,3}(?:\.\d+)?)%`)

func runYtdlp(exe string, args []string) error {
	cmd := exec.Command(exe, args...)
	cmd.SysProcAttr = hideWindow()
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	stderr, err := cmd.StderrPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("مش قادر أشغل yt-dlp.exe (%v)", err)
	}
	scan := func(r io.Reader) {
		sc := bufio.NewScanner(r)
		sc.Buffer(make([]byte, 64*1024), 1024*1024)
		for sc.Scan() {
			line := sc.Text()
			if m := pctRe.FindStringSubmatch(line); m != nil {
				if f, err := strconv.ParseFloat(m[1], 64); err == nil {
					setProgress(int(f))
				}
			}
		}
	}
	done := make(chan struct{}, 2)
	go func() { scan(stdout); done <- struct{}{} }()
	go func() { scan(stderr); done <- struct{}{} }()
	<-done
	<-done
	if err := cmd.Wait(); err != nil {
		return fmt.Errorf("yt-dlp رجع خطأ (%v)", err)
	}
	return nil
}

// ---------- updater ----------

type release struct {
	TagName string `json:"tag_name"`
	Assets  []struct {
		Name string `json:"name"`
		URL  string `json:"browser_download_url"`
		Size int64  `json:"size"`
	} `json:"assets"`
}

func httpGet(url string) ([]byte, error) {
	req, _ := http.NewRequest("GET", url, nil)
	req.Header.Set("User-Agent", "VeltoDownloader/"+appVersion+" (Windows)")
	client := &http.Client{Timeout: 25 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	return io.ReadAll(io.LimitReader(resp.Body, 4<<20))
}

func checkUpdate(silent bool) {
	body, err := httpGet(releasesAPI)
	if err != nil {
		if !silent {
			setStatus("تعذر التحقق من التحديث.")
		}
		return
	}
	var rel release
	if err := jsonUnmarshal(body, &rel); err != nil {
		return
	}
	latest := strings.TrimPrefix(rel.TagName, "v")
	if !isNewer(latest, appVersion) {
		if !silent {
			setStatus("أنت على أحدث إصدار (" + appVersion + ").")
		}
		return
	}
	var assetURL string
	var assetSize int64
	for _, a := range rel.Assets {
		if strings.HasSuffix(strings.ToLower(a.Name), ".zip") {
			assetURL = a.URL
			assetSize = a.Size
			break
		}
	}
	if assetURL == "" {
		return
	}
	msg := fmt.Sprintf("تحديث متاح: %s (%.1f ميجا).\nهيتنزل جوه البرنامج ويشتغل لوحده.", latest, float64(assetSize)/1048576)
	if walk.MsgBox(mw, "تحديث متاح", msg, walk.MsgBoxYesNo|walk.MsgBoxIconQuestion) != walk.DlgCmdYes {
		return
	}
	setStatus("جاري تنزيل التحديث...")
	go applyUpdate(assetURL)
}

func applyUpdate(url string) {
	tmp := os.TempDir()
	zipPath := filepath.Join(tmp, "velto-update.zip")
	dir := filepath.Join(tmp, "velto-update")
	os.RemoveAll(dir)
	os.MkdirAll(dir, 0o755)

	if err := downloadFile(url, zipPath); err != nil {
		setStatus("فشل تنزيل التحديث: " + err.Error())
		return
	}
	if err := unzip(zipPath, dir); err != nil {
		setStatus("فشل فك الضغط: " + err.Error())
		return
	}
	bat := filepath.Join(tmp, "velto-apply.bat")
	script := "@echo off\r\n" +
		"timeout /t 2 /nobreak >nul\r\n" +
		"xcopy /Y /E \"" + dir + "\\*\" \"" + exeDir() + "\\\" >nul\r\n" +
		"start \"\" \"" + filepath.Join(exeDir(), "VeltoDownloader.exe") + "\"\r\n" +
		"rmdir /s /q \"" + dir + "\"\r\n" +
		"del \"%~f0\"\r\n"
	if err := os.WriteFile(bat, []byte(script), 0o644); err != nil {
		setStatus("فشل تجهيز التحديث.")
		return
	}
	cmd := exec.Command("cmd", "/c", "start", "/min", "/b", bat)
	cmd.SysProcAttr = hideWindow()
	if err := cmd.Start(); err != nil {
		setStatus("فشل تشغيل التحديث.")
		return
	}
	mw.Synchronize(func() { mw.Close() })
}

func downloadFile(url, dst string) error {
	req, _ := http.NewRequest("GET", url, nil)
	req.Header.Set("User-Agent", "VeltoDownloader/"+appVersion)
	client := &http.Client{Timeout: 10 * time.Minute}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	f, err := os.Create(dst)
	if err != nil {
		return err
	}
	defer f.Close()
	total := resp.ContentLength
	var done int64
	buf := make([]byte, 128*1024)
	for {
		n, err := resp.Body.Read(buf)
		if n > 0 {
			f.Write(buf[:n])
			done += int64(n)
			if total > 0 {
				setProgress(int(done * 100 / total))
			}
		}
		if err != nil {
			break
		}
	}
	return nil
}

func unzip(src, dst string) error {
	r, err := zip.OpenReader(src)
	if err != nil {
		return err
	}
	defer r.Close()
	for _, f := range r.File {
		name := filepath.Base(f.Name)
		if name == "" || strings.Contains(f.Name, "..") {
			continue
		}
		outPath := filepath.Join(dst, name)
		if f.FileInfo().IsDir() {
			continue
		}
		rc, err := f.Open()
		if err != nil {
			return err
		}
		w, err := os.Create(outPath)
		if err != nil {
			rc.Close()
			return err
		}
		io.Copy(w, rc)
		w.Close()
		rc.Close()
	}
	return nil
}

func isNewer(a, b string) bool {
	pa := strings.Split(a, ".")
	pb := strings.Split(b, ".")
	n := len(pa)
	if len(pb) > n {
		n = len(pb)
	}
	for i := 0; i < n; i++ {
		var x, y int
		if i < len(pa) {
			x, _ = strconv.Atoi(pa[i])
		}
		if i < len(pb) {
			y, _ = strconv.Atoi(pb[i])
		}
		if x != y {
			return x > y
		}
	}
	return false
}
