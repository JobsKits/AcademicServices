// Created by Jobs on 2026年11月5日，星期四.
package platform

import (
	"cmp"
	"context"
	"encoding/base64"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"unicode"
)

const bannerImageLimit = 2 << 20

type Banner struct {
	ID        string `json:"id"`
	Title     string `json:"title"`
	Image     string `json:"image"`
	TargetURL string `json:"target_url"`
	Active    bool   `json:"active"`
	SortOrder int    `json:"sort_order"`
	Version   int    `json:"version"`
	Created   string `json:"created_at"`
	Updated   string `json:"updated_at"`
}
type BannerInput struct {
	Title           string `json:"title"`
	Image           string `json:"image"`
	TargetURL       string `json:"target_url"`
	Active          bool   `json:"active"`
	SortOrder       int    `json:"sort_order"`
	ExpectedVersion int    `json:"expected_version"`
}

func safeHTTPSURL(value string) bool {
	if len(value) > 4096 || strings.IndexFunc(value, unicode.IsControl) >= 0 || strings.Contains(value, "\\") {
		return false
	}
	u, err := url.Parse(value)
	return err == nil && u.Scheme == "https" && u.Hostname() != "" && u.User == nil
}
func validShopImage(value string, maxBytes int, allowEmpty bool) error {
	if value == "" && allowEmpty {
		return nil
	}
	if value == "" || len(value) > base64.StdEncoding.EncodedLen(maxBytes)+64 {
		return invalid("图片为空或超过大小限制")
	}
	if strings.HasPrefix(value, "data:image/png;base64,") || strings.HasPrefix(value, "data:image/jpeg;base64,") || strings.HasPrefix(value, "data:image/webp;base64,") {
		parts := strings.SplitN(value, ",", 2)
		decoded, err := base64.StdEncoding.DecodeString(parts[1])
		mediaType := strings.TrimSuffix(strings.TrimPrefix(parts[0], "data:"), ";base64")
		if err == nil && len(decoded) > 0 && len(decoded) <= maxBytes && http.DetectContentType(decoded) == mediaType {
			return nil
		}
		return invalid("图片须为大小有效的PNG、JPEG或WebP")
	}
	if safeHTTPSURL(value) {
		return nil
	}
	u, err := url.Parse(value)
	if err == nil && u.Scheme == "" && u.Host == "" && u.Path != "" && u.RawQuery == "" && u.Fragment == "" && !strings.HasPrefix(value, "//") && !strings.Contains(u.Path, "..") && !strings.ContainsAny(value, "\\\r\n\x00") {
		return nil
	}
	return invalid("图片须为HTTPS、打包资源地址或PNG/JPEG/WebP图片data URL")
}

// 主动删除最后一张图后保留空列表，兼容从未配置轮播的旧数据。
func (s *State) needsBannerSeeds() bool {
	return len(s.Banners) == 0 && !s.BannersCleared
}

func (s *State) orderedBanners(all bool) []*Banner {
	out := make([]*Banner, 0, len(s.Banners))
	for _, b := range s.Banners {
		if all || b.Active {
			out = append(out, b)
		}
	}
	slices.SortFunc(out, func(a, b *Banner) int {
		return cmp.Or(cmp.Compare(a.SortOrder, b.SortOrder), strings.Compare(a.ID, b.ID))
	})
	return out
}

func (e *Engine) Banners(ctx context.Context, all bool) ([]*Banner, error) {
	var out []*Banner
	err := e.Store.View(ctx, func(s *State) error {
		if !all && s.needsBannerSeeds() {
			out = defaultBanners()
			return nil
		}
		out = s.orderedBanners(all)
		for i, b := range out {
			out[i] = deliveredBanner(b)
		}
		return nil
	})
	return out, err
}

// Keep historic banner data intact while preventing a legacy link from opening plaintext.
func deliveredBanner(stored *Banner) *Banner {
	banner := *stored
	if banner.TargetURL != "" && !safeHTTPSURL(banner.TargetURL) {
		banner.TargetURL = ""
	}
	return &banner
}

func (e *Engine) SaveBanner(ctx context.Context, u User, id, key string, in BannerInput) (*Banner, error) {
	if u.Role != "admin" {
		return nil, denied()
	}
	if err := checkKey(key); err != nil {
		return nil, err
	}
	h := hash(struct {
		Path  string
		Input BannerInput
	}{"banners/" + id, in})
	var out *Banner
	err := e.Store.Update(ctx, func(s *State) error {
		if r, ok, err := shopRepeat(s, u, key, h); ok {
			if err != nil {
				return err
			}
			b := s.Banners[r.ResourceID]
			if b == nil {
				return missing()
			}
			out = deliveredBanner(b)
			return nil
		}
		if strings.TrimSpace(in.Title) == "" || len([]rune(in.Title)) > 120 || in.SortOrder < 0 || in.SortOrder > 1000000 {
			return invalid("轮播标题限120字，排序须为0至1000000")
		}
		if err := validShopImage(in.Image, bannerImageLimit, false); err != nil {
			return err
		}
		if in.TargetURL != "" && !safeHTTPSURL(in.TargetURL) {
			return invalid("轮播点击地址须为HTTPS绝对地址或留空")
		}
		now := e.Now()
		created := timestamp(now)
		version := 1
		bannerID := id
		if id != "" {
			b := s.Banners[id]
			if b == nil {
				return missing()
			}
			if b.Version != in.ExpectedVersion {
				return &Problem{409, "version_conflict", "轮播已变化，请刷新后核对"}
			}
			created = b.Created
			version = b.Version + 1
		} else {
			bannerID = uuid()
		}
		if s.Banners == nil {
			s.Banners = map[string]*Banner{}
		}
		b := &Banner{ID: bannerID, Title: strings.TrimSpace(in.Title), Image: in.Image, TargetURL: in.TargetURL, Active: in.Active, SortOrder: in.SortOrder, Version: version, Created: created, Updated: timestamp(now)}
		s.Banners[bannerID] = b
		s.BannersCleared = false
		shopEvent(s, u, bannerID, "save_banner", b.Title, "", "", now)
		s.ShopReceipts[receiptName(u, key)] = ShopReceipt{h, "banner", bannerID, "save_banner", u.ID, timestamp(now)}
		copy := *b
		out = &copy
		return nil
	})
	return out, err
}

type BannerAction struct {
	Action          string `json:"action"`
	ExpectedVersion int    `json:"expected_version"`
	NeighborID      string `json:"neighbor_id,omitempty"`
	NeighborVersion int    `json:"neighbor_version,omitempty"`
}

// 移动时校验当前行和相邻行，在一个事务内完成排序，避免两次保存产生中间状态。
func (e *Engine) ActBanner(ctx context.Context, u User, id, key string, in BannerAction) error {
	if u.Role != "admin" {
		return denied()
	}
	if err := checkKey(key); err != nil {
		return err
	}
	h := hash(struct {
		Path  string
		Input BannerAction
	}{"banners/" + id + "/actions", in})
	return e.Store.Update(ctx, func(s *State) error {
		if _, ok, err := shopRepeat(s, u, key, h); ok {
			return err
		}
		b := s.Banners[id]
		if b == nil {
			return missing()
		}
		if b.Version != in.ExpectedVersion {
			return &Problem{409, "version_conflict", "轮播已变化，请刷新后核对"}
		}
		now := e.Now()
		switch in.Action {
		case "activate", "deactivate":
			b.Active = in.Action == "activate"
			b.Version++
			b.Updated = timestamp(now)
		case "delete", "move_up", "move_down":
			rows := s.orderedBanners(true)
			at := slices.Index(rows, b)
			if in.Action == "delete" {
				rows = slices.Delete(rows, at, at+1)
				delete(s.Banners, id)
				s.BannersCleared = len(rows) == 0
			} else {
				to := at + 1
				if in.Action == "move_up" {
					to = at - 1
				}
				if to < 0 || to >= len(rows) || rows[to].ID != in.NeighborID || rows[to].Version != in.NeighborVersion {
					return &Problem{409, "version_conflict", "轮播顺序已变化，请刷新后核对"}
				}
				rows[at], rows[to] = rows[to], rows[at]
			}
			// 旧数据允许重复或不连续序号，按实际展示顺序归一化。
			for i, row := range rows {
				if row.SortOrder != i {
					row.SortOrder = i
					row.Version++
					row.Updated = timestamp(now)
				}
			}
		default:
			return invalid("不支持的轮播操作")
		}
		action := in.Action + "_banner"
		shopEvent(s, u, id, action, b.Title, "", "", now)
		s.ShopReceipts[receiptName(u, key)] = ShopReceipt{h, "banner_list", id, action, u.ID, timestamp(now)}
		return nil
	})
}
