package appstore

import (
	"context"
	"errors"
	"fmt"
	"strings"
)

// VersionName describes a single historical version with its human-readable version string.
type VersionName struct {
	ExternalVersionID string `json:"externalVersionId"`
	Version           string `json:"version"`
	ReleaseDate       string `json:"releaseDate,omitempty"`
}

// ListVersionNames returns the display version string for each available external version
// identifier. It reuses the App Store download-product metadata (bundleShortVersionString)
// and never downloads the app package itself.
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

	result := make([]VersionName, 0, len(versions.ExternalVersionIdentifiers))
	for _, id := range versions.ExternalVersionIdentifiers {
		if err := ctx.Err(); err != nil {
			return result, err
		}
		res, _, err := t.sendDownloadProduct(ctx, input.Account, input.App, guid, id, platform)
		if err != nil {
			return result, fmt.Errorf("failed to resolve version %s: %w", id, err)
		}
		if res.Data.FailureType != "" {
			return result, fmt.Errorf("received error for version %s: %s", id, res.Data.FailureType)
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
		result = append(result, name)
	}

	return result, nil
}
