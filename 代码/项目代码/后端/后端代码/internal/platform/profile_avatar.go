// Created by Jobs on 2026年12月15日，星期二.
package platform

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"image/color"
	"image/gif"
	"image/jpeg"
	"image/png"
	"net/http"
	"slices"
	"strings"
)

const (
	maxAvatarBytes        = 20 << 20
	maxAvatarLibraryBytes = 40 << 20
	maxAvatarCount        = 20
)

// Only the active image belongs in User. Previous images stay private to the account.
type avatarLibrary struct {
	CurrentID string          `json:"current_id,omitempty"`
	Previous  []profileAvatar `json:"previous,omitempty"`
}

type profileAvatar struct {
	ID      string `json:"id"`
	URL     string `json:"avatar_url"`
	Current bool   `json:"current"`
}

func validProfileAvatar(value string) error {
	header, encoded, ok := strings.Cut(value, ",")
	if !ok || len(encoded) > base64.StdEncoding.EncodedLen(maxAvatarBytes) || strings.ContainsAny(encoded, "\r\n") {
		return invalid("请选择不超过20MiB的头像")
	}
	data, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err != nil || len(data) == 0 || len(data) > maxAvatarBytes {
		return invalid("头像图片无效或超过20MiB")
	}
	// Check image headers without allocating the whole raster or each animation frame.
	switch header {
	case "data:image/png;base64":
		_, err = png.DecodeConfig(bytes.NewReader(data))
	case "data:image/jpeg;base64":
		_, err = jpeg.DecodeConfig(bytes.NewReader(data))
	case "data:image/gif;base64":
		_, err = gif.DecodeConfig(bytes.NewReader(data))
	case "data:image/webp;base64":
		if len(data) < 25 || http.DetectContentType(data) != "image/webp" ||
			(data[15] != 0x20 && data[15] != 'L' && data[15] != 'X') ||
			binary.LittleEndian.Uint32(data[4:8]) != uint32(len(data)-8) ||
			binary.LittleEndian.Uint32(data[16:20]) > uint32(len(data)-20) {
			return invalid("请选择有效的WebP头像")
		}
	default:
		return invalid("请上传PNG、JPEG、GIF或WebP头像")
	}
	if err != nil {
		return invalid("头像图片格式与内容不匹配")
	}
	return nil
}

// Profiles written before the gallery had no source flag. Recognize the old
// 64x64 tiled identicon so it does not become a deletable upload.
func assignedAvatar(value string) bool {
	const prefix = "data:image/png;base64,"
	if len(value) > 2048 || !strings.HasPrefix(value, prefix) {
		return false
	}
	data, err := base64.StdEncoding.DecodeString(value[len(prefix):])
	if err != nil {
		return false
	}
	cfg, err := png.DecodeConfig(bytes.NewReader(data))
	if err != nil || cfg.Width != 64 || cfg.Height != 64 {
		return false
	}
	img, err := png.Decode(bytes.NewReader(data))
	if err != nil {
		return false
	}
	background := color.RGBA{235, 239, 245, 255}
	foreground := color.RGBA{}
	for y := 0; y < 64; y++ {
		for x := 0; x < 64; x++ {
			c := color.RGBAModel.Convert(img.At(x, y)).(color.RGBA)
			if x < 60 && (c != img.At(59-x, y) || c != img.At(x/12*12, y/12*12)) {
				return false
			}
			if c == background {
				continue
			}
			if x >= 60 || c.A != 255 || c.R < 40 || c.R > 189 || c.G < 40 || c.G > 189 || c.B < 40 || c.B > 189 ||
				foreground.A != 0 && foreground != c {
				return false
			}
			foreground = c
		}
	}
	return true
}

func (a Account) avatarLibrary() avatarLibrary {
	if a.Avatars != nil {
		return *a.Avatars
	}
	// Give legacy uploads stable IDs without rewriting storage on a read.
	if a.User.AvatarURL == "" || assignedAvatar(a.User.AvatarURL) {
		return avatarLibrary{}
	}
	sum := sha256.Sum256([]byte(a.User.ID + "\x00" + a.User.AvatarURL))
	return avatarLibrary{CurrentID: fmt.Sprintf("%x", sum[:16])}
}

func (a *API) profileAvatars(w http.ResponseWriter, ctx context.Context, u User) {
	if u.Role != "admin" {
		fail(w, denied())
		return
	}
	var account Account
	err := a.engine.Store.View(ctx, func(s *State) error {
		var ok bool
		account, ok = a.allAccounts(s)[u.ID]
		if !ok {
			return missing()
		}
		return nil
	})
	if err != nil {
		fail(w, err)
		return
	}
	library := account.avatarLibrary()
	rows := make([]profileAvatar, 0, len(library.Previous)+1)
	if library.CurrentID != "" {
		rows = append(rows, profileAvatar{ID: library.CurrentID, URL: account.User.AvatarURL, Current: true})
	}
	rows = append(rows, library.Previous...)
	respond(w, http.StatusOK, map[string]any{"user": account.User, "avatars": rows})
}

func (a *Account) editAvatar(upload, selectID, deleteID *string) error {
	if upload == nil && selectID == nil && deleteID == nil {
		return nil
	}
	if a.User.Role != "admin" {
		if selectID != nil || deleteID != nil {
			return denied()
		}
		a.User.AvatarURL = *upload
		if *upload == "" {
			a.User.AvatarURL = randomAvatar()
		}
		return nil
	}
	library := a.avatarLibrary()
	current := profileAvatar{ID: library.CurrentID, URL: a.User.AvatarURL}
	var next profileAvatar
	switch {
	case upload != nil:
		if *upload == current.URL {
			return nil
		}
		if *upload == "" {
			next.URL = randomAvatar()
		} else if index := slices.IndexFunc(library.Previous, func(p profileAvatar) bool { return p.URL == *upload }); index >= 0 {
			next = library.Previous[index]
			library.Previous = slices.Delete(library.Previous, index, index+1)
		} else {
			next = profileAvatar{ID: uuid(), URL: *upload}
		}
	case selectID != nil:
		if *selectID != "" && *selectID == current.ID {
			return nil
		}
		index := slices.IndexFunc(library.Previous, func(p profileAvatar) bool { return p.ID == *selectID })
		if index < 0 {
			return avatarNotFound()
		}
		next = library.Previous[index]
		library.Previous = slices.Delete(library.Previous, index, index+1)
	case deleteID != nil:
		if *deleteID == "" || *deleteID != current.ID {
			index := slices.IndexFunc(library.Previous, func(p profileAvatar) bool { return p.ID == *deleteID })
			if index < 0 {
				return avatarNotFound()
			}
			library.Previous = slices.Delete(library.Previous, index, index+1)
			a.Avatars = &library
			return nil
		}
		current.ID = ""
		if len(library.Previous) > 0 {
			next = library.Previous[0]
			library.Previous = library.Previous[1:]
		} else {
			next.URL = randomAvatar()
		}
	}
	if current.ID != "" {
		library.Previous = append([]profileAvatar{current}, library.Previous...)
	}
	if next.ID != "" {
		size := avatarSize(next.URL)
		for _, old := range library.Previous {
			size += avatarSize(old.URL)
		}
		if len(library.Previous) >= maxAvatarCount || size > maxAvatarLibraryBytes {
			return &Problem{422, "avatar_library_full", "头像最多保存20张，合计40MiB，请先删除历史头像"}
		}
	}
	a.User.AvatarURL = next.URL
	library.CurrentID = next.ID
	a.Avatars = &library
	return nil
}

func avatarSize(url string) int {
	_, encoded, _ := strings.Cut(url, ",")
	return base64.RawStdEncoding.DecodedLen(len(strings.TrimRight(encoded, "=")))
}

func avatarNotFound() error {
	return &Problem{404, "avatar_not_found", "头像不存在或已删除，请刷新后重试"}
}
