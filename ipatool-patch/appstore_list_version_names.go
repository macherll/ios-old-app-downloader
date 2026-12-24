package appstore

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strconv"
	"strings"
	"sync"
)

// VersionName describes a single historical version with its human-readable version string.
type VersionName struct {
	ExternalVersionID string `json:"externalVersionId"`
	Version           string `json:"version"`
	ReleaseDate       string `json:"releaseDate,omitempty"`
}

// ListVersionNames returns the display version string for each available external version
// identifier. It reuses the App Store download-product metadata (bundleShortVersionString)
// and never downloads the app package itself. Requests run concurrently (default 8 workers).
func ListVersionNames(ctx context.Context, store AppStore, input ListVersionsInput) ([]VersionName, error) {
	t, ok := store.(*appstore)
	if !ok {
		return nil, errors.New("list version names is not supported by this app store implementation")
	}

	platform := input.Platform
	if platform == "" {
		platform = PlatformIPhone
	}

	versions, err := t.ListVersions(input)
	if err != nil {
		return nil, err
	}

	macAddr, err := t.machine.MacAddress()
	if err != nil {
		return nil, fmt.Errorf("failed to get mac address: %w", err)
	}
	guid := strings.ReplaceAll(strings.ToUpper(macAddr), ":", "")

	ids := versions.ExternalVersionIdentifiers
	workers := 8
	if v := os.Getenv("IPATOOL_VERSION_NAME_WORKERS"); v != "" {
		if n, err := strconv.Atoi(v); err == nil && n > 0 && n <= 32 {
			workers = n
		}
	}
	if workers > len(ids) {
		workers = len(ids)
	}
	if workers < 1 {
		workers = 1
	}

	result := make([]VersionName, len(ids))
	found := make([]bool, len(ids))
	var (
		mu       sync.Mutex
		firstErr error
		wg       sync.WaitGroup
	)
	jobs := make(chan int)
	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range jobs {
				if ctx.Err() != nil {
					return
				}
				id := ids[i]
				res, _, err := t.sendDownloadProduct(ctx, input.Account, input.App, guid, id, platform)
				if err != nil {
					mu.Lock()
					if firstErr == nil {
						firstErr = fmt.Errorf("failed to resolve version %s: %w", id, err)
					}
					mu.Unlock()
					continue
				}
				if res.Data.FailureType != "" {
					mu.Lock()
					if firstErr == nil {
						firstErr = fmt.Errorf("received error for version %s: %s", id, res.Data.FailureType)
					}
					mu.Unlock()
					continue
				}
				if len(res.Data.Items) == 0 {
					continue
				}
				item := res.Data.Items[0]
				name := VersionName{
					ExternalVersionID: id,
					Version:           fmt.Sprint(item.Metadata["bundleShortVersionString"]),
				}
				if rd, ok := item.Metadata["releaseDate"]; ok {
					name.ReleaseDate = fmt.Sprint(rd)
				}
				mu.Lock()
				result[i] = name
				found[i] = true
				mu.Unlock()
			}
		}()
	}
	for i := range ids {
		jobs <- i
	}
	close(jobs)
	wg.Wait()

	out := make([]VersionName, 0, len(ids))
	for i := range ids {
		if found[i] {
			out = append(out, result[i])
		}
	}
	if firstErr != nil {
		return out, firstErr
	}
	return out, nil
}
