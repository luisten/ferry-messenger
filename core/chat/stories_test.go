package chat

import (
	"encoding/json"
	"testing"
)

// Stories (stories.go) on the live run's captures (testdata/ig_stories_tamo.json, 2026-12-02): kivostudio's story as
// tamoveska's mailbox listed it and as the story query answered, in each state the run went through.

type storiesCapture struct {
	Ring        map[string]IGUser          `json:"ring"`
	Reel        map[string]json.RawMessage `json:"reel"`
	Tray        map[string]json.RawMessage `json:"tray"` // the story tray, live 2026-12-22: as tamoveska (new, seen), and kivostudio's own
	ReplyEvents map[string]struct {
		Delta json.RawMessage `json:"delta"`
	} `json:"reply_events"`
}

func stories(t *testing.T) storiesCapture {
	var s storiesCapture
	fixture(t, "ig_stories_tamo", &s)
	return s
}

// withRing is tamoveska's DM with kivostudio, read while the mailbox listed kivostudio as `ring`.
func withRing(t *testing.T, ring string) Thread {
	th := thread(t)
	u, ok := stories(t).Ring[ring]
	if !ok || len(th.Users) != 1 || th.Users[0].FBID != u.FBID {
		t.Fatalf("ring %q doesn't fit the thread's people", ring)
	}
	th.Users[0] = u
	return th
}

const (
	storyUp  = int64(1796203263) // the first two items' newest (Unix seconds)
	watching = (storyUp + 3600) * 1000
)

func ringOf(out []Envelope) (*Story, bool) {
	for _, e := range out {
		if e.Kind == "Stories" {
			s, ok := e.Stories[User(kivo)]
			return s, ok
		}
	}
	return nil, false
}

// The ring is Instagram's own rule on the three times every mailbox page and thread read carries.
func TestTheRingIsInstagramsRule(t *testing.T) {
	const day = 24 * 3600 * 1000
	rings := map[string][]Envelope{}
	for name, want := range map[string]Story{
		"new":                    {Until: 1796203263000 + day},
		"seen":                   {Seen: true, Until: 1796203263000 + day},
		"partly_seen":            {Until: 1796227623000 + day}, // seen older than the newest: new again
		"close_friends":          {Until: 1796228869000 + day, CloseFriendsUntil: 1796228869000 + day},
		"close_friends_then_new": {Until: 1796229308000 + day, CloseFriendsUntil: 1796228869000 + day}, // the star outlasts a newer story
	} {
		out := New(tamo).Load(withRing(t, name))
		if got, ok := ringOf(out); !ok || got == nil || *got != want {
			t.Errorf("%s: %+v, want %+v", name, got, want)
		}
		rings[name] = out[1:]
	}
	if _, ok := ringOf(New(tamo).Load(thread(t))); ok { // P0's capture: nobody had a story up
		t.Error("a ring without a story")
	}
	golden(t, "stories", rings)
}

// A ring changes with a read, is told once, and never comes from a request: watching would tell them we were there.
func TestRingsFollowReadsAndNeverARequest(t *testing.T) {
	c := New(tamo)
	c.Load(withRing(t, "new"))
	if _, ok := ringOf(c.Load(withRing(t, "new"))); ok {
		t.Error("the same ring told twice")
	}
	if s, _ := ringOf(c.Load(withRing(t, "seen"))); s == nil || !s.Seen { // watched in Instagram's app
		t.Error("seen elsewhere, still new here")
	}
	if s, _ := ringOf(c.Load(withRing(t, "partly_seen"))); s == nil || s.Seen {
		t.Error("a newer item, still seen")
	}
	if s, ok := ringOf(c.Load(thread(t))); !ok || s != nil { // the story ended: the ring goes
		t.Error("the ring stays without a story")
	}

	request := withRing(t, "new")
	request.SystemFolder = "PENDING"
	c = New(tamo)
	if _, ok := ringOf(c.Load(request)); ok {
		t.Error("a ring from a request")
	}
	if _, err := c.StoryOpen(RoomID(tamo, request.ID), User(kivo), watching); err != ErrRequest {
		t.Errorf("a story opened from a request: %v", err)
	}
}

// Back on screen, the inbox's first page is read again at most once a minute, and only its rings are taken: a story
// posted while the app was away shows, the chat keeps what its read had, and a request still has no ring.
func TestRingsAreReadAgainOnReturn(t *testing.T) {
	c := New(tamo)
	if !c.Back(watching) || c.Back(watching+59_999) || !c.Back(watching+60_000) {
		t.Error("not at most once a minute")
	}
	id := c.Load(withRing(t, "seen"))[0].Room
	events := len(c.rooms[id].events)
	page := withRing(t, "partly_seen") // a newer item since
	page.SlideMessages.Edges = nil
	if s, _ := ringOf(c.Rings([]Thread{page})); s == nil || s.Seen {
		t.Errorf("a newer item, still seen: %+v", s)
	}
	if len(c.rooms[id].events) != events {
		t.Error("the page's copy replaced the chat")
	}

	request := withRing(t, "seen")
	request.SystemFolder = "PENDING"
	c = New(tamo)
	c.Load(request)
	if _, ok := ringOf(c.Rings([]Thread{withRing(t, "partly_seen")})); ok {
		t.Error("a ring from a request")
	}
}

// Back on screen, the story tray is read too: one read with the rings of everyone the account follows, so a chat
// below the inbox's first page isn't left as the launch read it. Never a ring from a request, for someone we have no
// chat with, or for the account's own story (which its own tray lists).
func TestTheTrayBringsRingsForEveryChat(t *testing.T) {
	const day = 24 * 3600 * 1000
	tray := stories(t).Tray
	c := New(tamo)
	c.Load(withRing(t, "seen"))          // as the launch read it
	out, err := c.TrayRings(tray["new"]) // a story posted since
	if s, _ := ringOf(out); err != nil || s == nil || *s != (Story{Until: 1797882775000 + day}) {
		t.Errorf("a new story in the tray: %+v (%v)", s, err)
	}
	if out, _ := c.TrayRings(tray["new"]); len(out) != 0 {
		t.Error("the same ring told twice")
	}
	out, _ = c.TrayRings(tray["seen"]) // watched in Instagram's app
	if s, _ := ringOf(out); s == nil || !s.Seen {
		t.Errorf("seen elsewhere, still new here: %+v", s)
	}
	if out, _ := c.TrayRings(tray["new"]); len(out) != 0 { // a copy that's behind: the seen time never goes back
		t.Error("seen, then new again")
	}

	request := withRing(t, "seen")
	request.SystemFolder = "PENDING"
	c = New(tamo)
	c.Load(request)
	if out, _ := c.TrayRings(tray["new"]); len(out) != 0 {
		t.Error("a ring from a request")
	}
	if out, _ := New(tamo).TrayRings(tray["new"]); len(out) != 0 {
		t.Error("a ring for someone we have no chat with")
	}
	c = New(kivo)
	c.Load(withRing(t, "seen")) // a thread that lists the account itself
	if out, _ := c.TrayRings(tray["own"]); len(out) != 0 {
		t.Error("a ring for the account's own story")
	}
	if _, err := c.TrayRings([]byte("<html>")); err == nil {
		t.Error("a page instead of the tray, and no error")
	}
}

// Opening a story is one read, of the person's Instagram user ID, and only for someone else in a chat of ours whose
// story is still up.
func TestOpeningAStory(t *testing.T) {
	c := New(tamo)
	id := c.Load(withRing(t, "new"))[0].Room
	if reel, err := c.StoryOpen(id, User(kivo), watching); err != nil || reel != "4200000302" {
		t.Errorf("reel %q (%v)", reel, err)
	}
	for name, open := range map[string]func() (string, error){
		"a fixture room":    func() (string, error) { return c.StoryOpen("!debug-fixture", User(kivo), watching) },
		"our own story":     func() (string, error) { return c.StoryOpen(id, Me, watching) },
		"someone not in it": func() (string, error) { return c.StoryOpen(id, User("17841400000000999"), watching) },
		"a story a day old": func() (string, error) { return c.StoryOpen(id, User(kivo), (storyUp+24*3600)*1000) },
		"someone with no ring": func() (string, error) {
			c := New(tamo)
			return c.StoryOpen(c.Load(thread(t))[0].Room, User(kivo), watching)
		},
	} {
		if reel, err := open(); err == nil || reel != "" {
			t.Errorf("%s: opened %q", name, reel)
		}
	}
}

// The story query's answer becomes the viewer's reel: items oldest first, starting on the first one past the seen
// time, each with what Instagram says of it.
func TestReadingAStory(t *testing.T) {
	s := stories(t)
	c := New(tamo)
	id := c.Load(withRing(t, "new"))[0].Room
	read := func(name string) *Reel {
		t.Helper()
		reel, _, err := c.StoryRead(id, User(kivo), s.Reel[name])
		if err != nil || reel == nil {
			t.Fatalf("%s: %v", name, err)
		}
		return reel
	}
	reel := read("new")
	if len(reel.Items) != 2 || reel.Start != 0 || reel.ReplyRoom != id || reel.User != User(kivo) {
		t.Fatalf("new: %+v", reel)
	}
	video, photo := reel.Items[0], reel.Items[1]
	if !video.Video || video.Duration != 20.01 || video.Preview == "" || video.URL == video.Preview || video.TS != 1796203242000 ||
		video.ID != "4000000000000000001" || !video.CanReply || video.Liked || video.Seen || video.CloseFriends {
		t.Errorf("the video: %+v", video)
	}
	if photo.Video || photo.Preview != "" || photo.Width != 1179 || photo.Height != 2096 || photo.Duration != 0 {
		t.Errorf("the photo: %+v", photo)
	}
	if !read("liked").Items[0].Liked {
		t.Error("our like")
	}
	golden(t, "story", reel)

	if reel := read("partly_seen"); len(reel.Items) != 3 || reel.Start != 2 || !reel.Items[1].Seen || reel.Items[2].Seen {
		t.Errorf("partly seen starts at %d", reel.Start)
	}
	if read("seen").Start != 0 { // all seen: from the top
		t.Error("a seen story doesn't start at its first item")
	}
	if reel := read("close_friends"); !reel.Items[3].CloseFriends || reel.Items[2].CloseFriends || reel.Start != 3 {
		t.Error("the close-friends item")
	}
	for _, item := range read("replies_off").Items { // an account setting: every item, older ones too
		if item.CanReply {
			t.Error("replies off, but an item takes them")
		}
	}
}

// A story read knows more than the mailbox did: its seen time and newest item correct the ring, and one that ended
// since takes it away.
func TestAStoryReadCorrectsTheRing(t *testing.T) {
	s := stories(t)
	c := New(tamo)
	id := c.Load(withRing(t, "new"))[0].Room
	_, out, _ := c.StoryRead(id, User(kivo), s.Reel["seen"]) // a third item, and all three watched elsewhere
	if ring, _ := ringOf(out); ring == nil || !ring.Seen || ring.Until != (1796227623+24*3600)*1000 {
		t.Errorf("ring %+v", ring)
	}
	_, out, _ = c.StoryRead(id, User(kivo), s.Reel["close_friends"])
	if ring, _ := ringOf(out); ring == nil || ring.Seen || ring.CloseFriendsUntil == 0 {
		t.Errorf("close friends: %+v", ring)
	}
	reel, out, err := c.StoryRead(id, User(kivo), []byte(`{"data":{"xdt_api__v1__feed__reels_media":{"reels_media":[]}}}`))
	if ring, ok := ringOf(out); reel != nil || err != nil || !ok || ring != nil {
		t.Errorf("ended: reel %v, ring %v (%v)", reel, ring, err)
	}
	if _, err := c.StoryOpen(id, User(kivo), watching); err != ErrNoStory {
		t.Error("an ended story opens")
	}
}

// "Seen" goes once per item, only past Instagram's seen time, and the ring turns grey with the newest item's answer.
// A read that left before Instagram caught up doesn't bring the ring back.
func TestSeenOncePerItem(t *testing.T) {
	s := stories(t)
	c := New(tamo)
	id := c.Load(withRing(t, "partly_seen"))[0].Room
	if _, err := c.StorySeen(id, User(kivo), "4000000000000000006"); err != ErrNoStoryItem {
		t.Error("seen without a read")
	}
	reel, _, _ := c.StoryRead(id, User(kivo), s.Reel["partly_seen"])
	if m, err := c.StorySeen(id, User(kivo), reel.Items[0].ID); m != nil || err != nil { // Instagram has it
		t.Errorf("an item at the seen time: %+v (%v)", m, err)
	}
	last := reel.Items[2]
	m, err := c.StorySeen(id, User(kivo), last.ID)
	if err != nil || m == nil || *m != (StoryMark{User: User(kivo), Reel: "4200000302", Item: last.ID, TakenAt: 1796227623}) {
		t.Fatalf("seen: %+v (%v)", m, err)
	}
	if again, _ := c.StorySeen(id, User(kivo), last.ID); again != nil {
		t.Error("a second seen for the same item")
	}
	if out := c.StoryMarked(*m, false); out != nil { // it failed: the ring stays, and the item may go again
		t.Error("a failed seen changed the ring")
	}
	if m, _ = c.StorySeen(id, User(kivo), last.ID); m == nil {
		t.Fatal("no second try after a failure")
	}
	if ring, _ := ringOf(c.StoryMarked(*m, true)); ring == nil || !ring.Seen {
		t.Errorf("after the newest item: %+v", ring)
	}
	if _, ok := ringOf(c.Load(withRing(t, "partly_seen"))); ok { // Instagram's copy, 4 s behind
		t.Error("a stale read made the story new again")
	}
	if again, _ := c.StorySeen(id, User(kivo), last.ID); again != nil {
		t.Error("seen again after it was marked")
	}
}

// A like needs an item of the story just read; a reply goes to our DM with them, unless replies are off. Neither in a
// request.
func TestLikesAndReplies(t *testing.T) {
	s := stories(t)
	c := New(tamo)
	id := c.Load(withRing(t, "new"))[0].Room
	reel, _, _ := c.StoryRead(id, User(kivo), s.Reel["new"])
	item := reel.Items[0].ID
	if err := c.StoryLike(id, User(kivo), item); err != nil {
		t.Errorf("a like: %v", err)
	}
	if c.StoryLike(id, User(kivo), "1") != ErrNoStoryItem || c.StoryLike("!debug-fixture", User(kivo), item) != ErrUnknownRoom {
		t.Error("a like on something else")
	}
	c.SetTyping(id, true, at)
	room, th, reelID, typingOff, err := c.StoryReply(id, User(kivo), item)
	if err != nil || room != id || th != "1700000000000301" || reelID != "4200000302" || !typingOff {
		t.Errorf("a reply: %q %q %q %v (%v)", room, th, reelID, typingOff, err)
	}
	c.StoryRead(id, User(kivo), s.Reel["replies_off"])
	if _, _, _, _, err := c.StoryReply(id, User(kivo), item); err != ErrNoReplies {
		t.Errorf("a reply with replies off: %v", err)
	}

	// The same person as a request: nothing at all.
	request := withRing(t, "new")
	request.SystemFolder = "PENDING"
	c = New(tamo)
	id = c.Load(request)[0].Room
	if _, _, err := c.StoryRead(id, User(kivo), s.Reel["new"]); err != ErrRequest {
		t.Error("a story read in a request")
	}
	if _, err := c.StorySeen(id, User(kivo), item); err != ErrRequest {
		t.Error("seen in a request")
	}
	if c.StoryLike(id, User(kivo), item) != ErrRequest {
		t.Error("a like in a request")
	}
	if _, _, _, _, err := c.StoryReply(id, User(kivo), item); err != ErrRequest {
		t.Error("a reply in a request")
	}
}

// A reply's echo is a message the engine already maps: the story's card with our words under it, carrying the
// offline threading ID that clears the local echo; on the other side it's unread.
func TestAStoryReplyArrivesAsAMessage(t *testing.T) {
	s := stories(t)
	c := New(tamo)
	c.Load(thread(t))
	out, _ := c.Delta(s.ReplyEvents["sender"].Delta)
	if len(out) != 1 || len(out[0].Update.Timeline.Events) != 1 {
		t.Fatalf("sender: %v", out)
	}
	e := out[0].Update.Timeline.Events[0]
	if e.Sender != Me || e.Content[shareTextKey] != "Story reply test" || e.Unsigned == nil || e.Unsigned.TransactionID != "7533826125068242986" ||
		out[0].Update.UnreadNotifications.NotificationCount != 0 {
		t.Errorf("our reply: %+v", e)
	}
	k := New(kivo)
	k.Load(thread(t))
	out, _ = k.Delta(s.ReplyEvents["receiver"].Delta)
	if len(out) != 1 || out[0].Update.Timeline.Events[0].Sender != User(tamo) || out[0].Update.UnreadNotifications.NotificationCount != 1 {
		t.Errorf("receiver: %v", out)
	}
}

// "Load video" on a shared story is the same query, opened on that item; a reply's answer is its message's ID.
func TestSharedStoryMediaAndTheReplysID(t *testing.T) {
	s := stories(t)
	video, err := StoryMedia(s.Reel["new"], "4000000000000000001")
	if err != nil || !video.Video || video.URL == "" || video.Duration != 20.01 || video.Width != 716 {
		t.Errorf("the video: %+v (%v)", video, err)
	}
	if photo, err := StoryMedia(s.Reel["new"], "4000000000000000004"); err != nil || photo.Video || photo.URL == "" {
		t.Errorf("the photo: %+v (%v)", photo, err)
	}
	if _, err := StoryMedia(s.Reel["new"], "1"); err == nil {
		t.Error("an item the story doesn't have")
	}
	var answers struct {
		Answers map[string]json.RawMessage `json:"answers"`
	}
	fixture(t, "ig_stories_tamo", &answers)
	if id := StoryReplyID(answers.Answers["reply"]); id != "mid.$cAAAy8NQIKzyoZ2ER-GiNhvHgQBAq" {
		t.Errorf("the reply's ID: %q", id)
	}
}
