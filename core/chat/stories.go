package chat

import (
	"encoding/json"
	"errors"
	"strconv"
	"strings"
)

// Stories of the people in an account's chats (docs/spikes/2026-11-26-stories.md, live 2026-12-02): the ring on their
// picture, and the rules for opening a story, "seen", likes and replies. The ring is free: every mailbox page and
// thread read already says when each person's newest story went up and how far this account has seen. No live event
// tells of a story, so the ring is as fresh as the last read.

const storyLife = 24 * 3600 * 1000 // how long a story stays up (ms)

var (
	ErrNoStory     = errors.New("This story has ended.")
	ErrNoStoryItem = errors.New("That isn't in the story any more.")
	ErrNoReplies   = errors.New("This story doesn't take replies.")
)

// seconds is one of Instagram's Unix times, 0 for null: the seen time is `null` until something was seen, and the
// library types it `any`, so a string is read too.
type seconds int64

func (s *seconds) UnmarshalJSON(b []byte) error {
	f, _ := strconv.ParseFloat(strings.Trim(string(b), `"`), 64)
	*s = seconds(f)
	return nil
}

// story is what Instagram says of someone's story, for this account (Unix seconds, 0 for none): when the newest item
// went up, the newest for close friends, and the newest this account has seen.
type story struct{ latest, besties, seen int64 }

// Story is a person's ring: a story is up until `until` (ms; the app's clock ends it, as its copy can be a day old),
// new or seen, and new for close friends (the star) until `close_friends_until`.
type Story struct {
	Seen              bool  `json:"seen"`
	Until             int64 `json:"until"`
	CloseFriendsUntil int64 `json:"close_friends_until,omitempty"`
}

// ring is Instagram's own rule (its DM page's `useIGDStoryRingStateOffMsys`): no story without a newest item, seen
// once the seen time reaches it, else new; and new for close friends while the newest close-friends item is past the
// seen time too, even under a newer ordinary one (live: the mailbox kept `latest_besties_reel_media` then).
func (s story) ring() *Story {
	if s.latest == 0 {
		return nil
	}
	ring := &Story{Seen: s.seen >= s.latest, Until: s.latest*1000 + storyLife}
	if !ring.Seen && s.besties > s.seen {
		ring.CloseFriendsUntil = s.besties*1000 + storyLife
	}
	return ring
}

// sawStory is what a read says of someone's story; `out` is their ring when it changed. The seen time never goes
// back: Instagram's copies took 4 to 8 s to show a "seen" sent from here (live), and a read in between said new.
func (c *Chats) sawStory(fbid string, s story) (out []Envelope) {
	old := c.stories[fbid]
	s.seen = max(s.seen, old.seen)
	if s == old {
		return nil
	}
	c.stories[fbid] = s
	if old.ring() == nil && s.ring() == nil {
		return nil
	}
	return []Envelope{{Kind: "Stories", Stories: map[string]*Story{User(fbid): s.ring()}}}
}

// storiesOf are the rings of a thread's people, those that changed.
func (c *Chats) storiesOf(users []IGUser) (out []Envelope) {
	for _, u := range users {
		if u.FBID != "" && u.FBID != c.Account {
			out = append(out, c.sawStory(u.FBID, story{int64(u.LatestReel), int64(u.BestiesReel), int64(u.ReelSeen)})...)
		}
	}
	return out
}

// Rings are the story rings of a mailbox page read again (`Back`), those that changed, for chats already here and
// not requests. Nothing else of the page is taken: the socket brought what came meanwhile, and a page's copy of a
// chat lacks what its read had (reactions, edits: P1).
func (c *Chats) Rings(threads []Thread) (out []Envelope) {
	for _, t := range threads {
		if r := c.rooms[RoomID(c.Account, t.ID)]; r != nil && !r.isRequest() {
			out = append(out, c.storiesOf(t.Users)...)
		}
	}
	return out
}

// TrayRings reads the story tray's answer (`PolarisStoriesV3TrayContainerQuery`, the web home page's: live
// 2026-12-22): the rings of the people this account follows who have a story up, those that changed, for people in a
// chat already here that isn't a request. One read for every chat, where a mailbox page (`Rings`) only has its own:
// below the inbox's first page a ring was as old as the launch. It knows nothing of people we don't follow, and
// someone missing from it may be just that, so no ring goes by it (the 24 hours end it, or a read of their chat).
// The account's own story is in its own tray (live): never a ring.
func (c *Chats) TrayRings(answer []byte) (out []Envelope, err error) {
	var a struct {
		Data struct {
			Feed struct {
				Tray []struct {
					ID      string  `json:"id"` // the person's Instagram user ID
					Latest  seconds `json:"latest_reel_media"`
					Besties seconds `json:"latest_besties_reel_media"`
					Seen    seconds `json:"seen"`
				} `json:"tray"`
			} `json:"xdt_api__v1__feed__reels_tray"`
		} `json:"data"`
	}
	if err := json.Unmarshal(answer, &a); err != nil {
		return nil, err
	}
	for _, t := range a.Data.Feed.Tray {
		if fbid := c.fbidByUserID[t.ID]; fbid != "" && fbid != c.Account && c.inAChat(fbid) {
			out = append(out, c.sawStory(fbid, story{int64(t.Latest), int64(t.Besties), int64(t.Seen)})...)
		}
	}
	return out, nil
}

// inAChat says whether someone is in a chat of ours that isn't a request.
func (c *Chats) inAChat(fbid string) bool {
	for _, r := range c.rooms {
		if _, member := r.state["m.room.member"][User(fbid)]; member && !r.isRequest() {
			return true
		}
	}
	return false
}

// storyOf is whose story `user` (a room's user ID) names in `room`: someone else in a chat this engine made. Never in
// a request: watching tells them we were there, and a request promises they can't tell we've read it until we accept.
func (c *Chats) storyOf(room, user string) (fbid string, err error) {
	r, err := c.room(room)
	if err != nil {
		return "", err
	}
	if r.isRequest() {
		return "", ErrRequest
	}
	fbid, ok := strings.CutPrefix(user, User(""))
	if _, member := r.state["m.room.member"][user]; !ok || !member || fbid == c.Account {
		return "", ErrNoStory
	}
	return fbid, nil
}

// StoryOpen is a story opened from `room`: whose reel to read (their Instagram user ID; the mailbox's `pk` is empty).
// One read per open: the viewer works from its answer (`StoryRead`) until it closes. Nothing is asked for a story
// that ended by our own clock.
func (c *Chats) StoryOpen(room, user string, now int64) (reel string, err error) {
	fbid, err := c.storyOf(room, user)
	if err != nil {
		return "", err
	}
	if s := c.stories[fbid]; c.userIDs[fbid] == "" || s.latest == 0 || s.latest*1000+storyLife <= now {
		return "", ErrNoStory
	}
	return c.userIDs[fbid], nil
}

// Reel is someone's story as the viewer shows it: its items, oldest first, and where to start.
type Reel struct {
	User  string      `json:"user"`
	Items []StoryItem `json:"items"`
	// The first item past the seen time, or the first one when all are seen.
	Start int `json:"start"`
	// The chat a reply goes to: our DM with them on this account. "" without one (someone in a group we've never
	// messaged), or while it's a request.
	// ponytail: the reply's `recipient_users` form (no thread yet) was never tried live; use it here once it is.
	ReplyRoom string `json:"reply_room,omitempty"`
}

// StoryItem is one photo or video of a story. `id` is Instagram's `pk`.
type StoryItem struct {
	ID           string  `json:"id"`
	TS           int64   `json:"ts"` // when it went up (ms)
	Video        bool    `json:"video,omitempty"`
	URL          string  `json:"url"`
	Preview      string  `json:"preview,omitempty"` // a video's still
	Width        float64 `json:"w,omitempty"`
	Height       float64 `json:"h,omitempty"`
	Duration     float64 `json:"duration,omitempty"` // a video's, in seconds
	Liked        bool    `json:"liked,omitempty"`
	CanReply     bool    `json:"can_reply,omitempty"` // an account setting: every item says the same, and it can change between two reads (live)
	CloseFriends bool    `json:"close_friends,omitempty"`
	Seen         bool    `json:"seen,omitempty"` // at or before the seen time when read
}

type reelItem struct {
	takenAt  int64 // Unix seconds
	canReply bool
}

// readReel reads the story query's answer (`PolarisStoriesV3ReelPageStandaloneQuery`): the first reel's items, oldest
// first, with its seen time and its newest item's (Unix seconds). No items: the story has ended.
func readReel(answer []byte) (items []StoryItem, seen, latest int64, err error) {
	var a struct {
		Data struct {
			Feed struct {
				Reels []struct {
					Seen   seconds `json:"seen"`
					Latest seconds `json:"latest_reel_media"`
					Items  []struct {
						PK       string  `json:"pk"`
						TakenAt  seconds `json:"taken_at"`
						Type     int     `json:"media_type"` // 1 photo, 2 video
						Width    float64 `json:"original_width"`
						Height   float64 `json:"original_height"`
						Duration float64 `json:"video_duration"`
						Liked    bool    `json:"has_liked"`
						CanReply bool    `json:"can_reply"`
						Audience string  `json:"audience"` // "besties" for close friends, else null
						Images   struct {
							Candidates []struct {
								URL    string  `json:"url"`
								Width  float64 `json:"width"`
								Height float64 `json:"height"`
							} `json:"candidates"`
						} `json:"image_versions2"`
						Videos []struct {
							URL string `json:"url"`
						} `json:"video_versions"` // best first
					} `json:"items"`
				} `json:"reels_media"`
			} `json:"xdt_api__v1__feed__reels_media"`
		} `json:"data"`
	}
	if err := json.Unmarshal(answer, &a); err != nil || len(a.Data.Feed.Reels) == 0 {
		return nil, 0, 0, err
	}
	read := a.Data.Feed.Reels[0]
	seen, latest = int64(read.Seen), int64(read.Latest)
	for _, it := range read.Items {
		at := int64(it.TakenAt)
		latest = max(latest, at)
		item := StoryItem{ID: it.PK, TS: at * 1000, Video: it.Type == 2, Width: it.Width, Height: it.Height, Liked: it.Liked,
			CanReply: it.CanReply, CloseFriends: it.Audience == "besties"}
		var area float64
		for _, im := range it.Images.Candidates {
			if im.Width*im.Height > area {
				item.URL, area = im.URL, im.Width*im.Height
			}
		}
		if item.Video && len(it.Videos) > 0 {
			item.Preview, item.URL, item.Duration = item.URL, it.Videos[0].URL, it.Duration
		}
		if item.ID != "" && item.URL != "" {
			items = append(items, item)
		}
	}
	return items, seen, latest, nil
}

// StoryRead is the story query's answer for a story opened from `room`: the reel for the viewer, nil when the story
// has ended (its ring goes), and the ring as the reel has it, which is newer than the mailbox's.
func (c *Chats) StoryRead(room, user string, answer []byte) (*Reel, []Envelope, error) {
	fbid, err := c.storyOf(room, user)
	if err != nil {
		return nil, nil, err
	}
	items, seen, latest, err := readReel(answer)
	if err != nil {
		return nil, nil, err
	}
	if len(items) == 0 {
		delete(c.reels, fbid)
		return nil, c.sawStory(fbid, story{}), nil
	}
	state := story{latest: latest, seen: max(seen, c.stories[fbid].seen)}
	reel := &Reel{User: user, Items: items}
	known := map[string]reelItem{}
	for i := range items {
		it := &items[i]
		it.Seen = it.TS/1000 <= state.seen
		if it.CloseFriends {
			state.besties = max(state.besties, it.TS/1000)
		}
		known[it.ID] = reelItem{it.TS / 1000, it.CanReply}
	}
	for i, it := range items {
		if !it.Seen {
			reel.Start = i
			break
		}
	}
	if dm := c.ExistingDM(fbid); dm != "" && !c.rooms[dm].isRequest() {
		reel.ReplyRoom = dm
	}
	c.reels[fbid] = known
	return reel, c.sawStory(fbid, state), nil
}

// StoryMedia is "Load video" on a shared story: the item `pk` of the story query's answer, at its best size.
func StoryMedia(answer []byte, pk string) (Resolved, error) {
	items, _, _, err := readReel(answer)
	for _, it := range items {
		if it.ID == pk {
			return Resolved{URL: it.URL, Video: it.Video, Width: it.Width, Height: it.Height, Duration: it.Duration}, nil
		}
	}
	if err == nil {
		err = ErrNoStory
	}
	return Resolved{}, err
}

// StoryReplyID reads a story reply's answer (`IGDirectStoryShareReplyMutation`): Instagram's ID for the message.
func StoryReplyID(answer []byte) string {
	var r struct {
		Data struct {
			Sent struct {
				ID string `json:"id"`
			} `json:"direct_story_share_reply_with_slide_message_response"`
		} `json:"data"`
	}
	_ = json.Unmarshal(answer, &r)
	return r.Data.Sent.ID
}

// StoryMark is a "seen" to send (`PolarisAPIReelSeenMutation`, with the time it's sent): the item by its `pk`.
type StoryMark struct {
	User    string // whose story, as the room names them
	Reel    string // their Instagram user ID: the reel's, and the item's owner
	Item    string
	TakenAt int64 // Unix seconds
}

// StorySeen is an item that counted as seen (shown, liked or replied to): what to tell Instagram,
// nil when there's nothing to. Once per item, and only for an item past the seen time: Instagram keeps one seen time
// per story, not one per item, so an older item is seen already as far as it tells.
// ponytail: an item skipped and watched later isn't sent, so we're missing from its viewers; whether a "seen" for an
// older item moves Instagram's seen time back isn't known. Check that live before sending those.
func (c *Chats) StorySeen(room, user, item string) (*StoryMark, error) {
	fbid, err := c.storyOf(room, user)
	if err != nil {
		return nil, err
	}
	it, ok := c.reels[fbid][item]
	if !ok {
		return nil, ErrNoStoryItem
	}
	if it.takenAt <= c.stories[fbid].seen || c.storySent[item] {
		return nil, nil
	}
	c.storySent[item] = true
	return &StoryMark{User: user, Reel: c.userIDs[fbid], Item: item, TakenAt: it.takenAt}, nil
}

// StoryMarked is Instagram's answer to a "seen": the seen time is that item's now, so after the newest one the ring
// is grey without waiting for a read (which agrees a few seconds later, live). A failed one may be sent again the
// next time the item shows.
func (c *Chats) StoryMarked(m StoryMark, ok bool) []Envelope {
	if !ok {
		delete(c.storySent, m.Item)
		return nil
	}
	fbid := strings.TrimPrefix(m.User, User(""))
	s := c.stories[fbid]
	s.seen = max(s.seen, m.TakenAt)
	return c.sawStory(fbid, s)
}

// StoryLike allows a like, or taking it back, on an item of the story last read: never in a request. A like isn't a
// message, and it doesn't mark the item seen on Instagram's side (live), so `StorySeen` follows it.
func (c *Chats) StoryLike(room, user, item string) error {
	fbid, err := c.storyOf(room, user)
	if err == nil {
		if _, ok := c.reels[fbid][item]; !ok {
			err = ErrNoStoryItem
		}
	}
	return err
}

// StoryReply is a reply to an item: a message in our DM with them (`room`, its `thread`), about `reel`'s item.
// "typing" stops if we'd said it there. Never to a request, nor when replies are off.
func (c *Chats) StoryReply(from, user, item string) (room, thread, reel string, typingOff bool, err error) {
	fbid, err := c.storyOf(from, user)
	if err != nil {
		return "", "", "", false, err
	}
	it, ok := c.reels[fbid][item]
	if !ok {
		return "", "", "", false, ErrNoStoryItem
	}
	if room = c.ExistingDM(fbid); room == "" || !it.canReply {
		return "", "", "", false, ErrNoReplies
	}
	request, typingOff, err := c.BeforeSend(room)
	if err == nil && request {
		err = ErrRequest
	}
	return room, c.rooms[room].thread, c.userIDs[fbid], typingOff, err
}
