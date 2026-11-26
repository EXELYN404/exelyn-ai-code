-- +goose Up
-- SQL in this section will be executed when the migration is applied

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Users profiles table - one row per Supabase authenticated user
CREATE TABLE IF NOT EXISTS users_profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    username TEXT UNIQUE,
    full_name TEXT,
    avatar_url TEXT,
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

-- Projects table - folder grouping for chats
CREATE TABLE IF NOT EXISTS projects (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name TEXT NOT NULL,
    description TEXT,
    folder_path TEXT,
    owner_id UUID REFERENCES users_profiles(id) ON DELETE CASCADE,
    is_default BOOLEAN DEFAULT FALSE,
    config JSONB DEFAULT '{}',
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

-- Chats table - chat sessions with multi-user isolation
CREATE TABLE IF NOT EXISTS chats (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL DEFAULT '',
    kind TEXT NOT NULL CHECK (kind IN ('model', 'agent')),
    target TEXT NOT NULL,
    cwd TEXT NOT NULL DEFAULT '',
    owner_id UUID REFERENCES users_profiles(id) ON DELETE CASCADE,
    project_id UUID REFERENCES projects(id) ON DELETE SET NULL,
    config JSONB DEFAULT '{}',
    pinned BOOLEAN DEFAULT FALSE,
    archived BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

-- Messages table - message history with branching/versioning support
CREATE TABLE IF NOT EXISTS messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    chat_id UUID NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant')),
    content TEXT NOT NULL DEFAULT '',
    parts JSONB DEFAULT '[]',
    meta JSONB DEFAULT '{}',
    parent_id UUID REFERENCES messages(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT now()
);

-- Create index for chat messages ordering
CREATE INDEX IF NOT EXISTS messages_chat_id ON messages (chat_id, created_at);
CREATE INDEX IF NOT EXISTS messages_parent ON messages (parent_id);

-- User settings table - per-user API keys and preferences
CREATE TABLE IF NOT EXISTS user_settings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES users_profiles(id) ON DELETE CASCADE UNIQUE,
    openai_api_key TEXT,
    openrouter_api_key TEXT,
    anthropic_api_key TEXT,
    groq_api_key TEXT,
    default_model TEXT DEFAULT 'gpt-4o',
    theme_preference TEXT DEFAULT 'dark',
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

-- Indexes for chat lookups
CREATE INDEX IF NOT EXISTS chats_owner_id ON chats (owner_id);
CREATE INDEX IF NOT EXISTS chats_project_id ON chats (project_id);
CREATE INDEX IF NOT EXISTS chats_updated_at ON chats (updated_at DESC);

-- Indexes for message lookups
CREATE INDEX IF NOT EXISTS messages_chat_created ON messages (chat_id, created_at);

-- RLS Policies

-- Users profiles RLS
ALTER TABLE users_profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can view own profile" ON users_profiles
    USING (auth.uid() = id);
CREATE POLICY "Users can insert own profile" ON users_profiles
    WITH CHECK (auth.uid() = id);

-- Projects RLS
ALTER TABLE projects ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can view own projects" ON projects
    USING (owner_id = auth.uid());
CREATE POLICY "Users can create projects" ON projects
    WITH CHECK (owner_id = auth.uid());
CREATE POLICY "Users can update own projects" ON projects
    USING (owner_id = auth.uid());

-- Chats RLS
ALTER TABLE chats ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can view own chats" ON chats
    USING (owner_id = auth.uid());
CREATE POLICY "Users can create chats" ON chats
    WITH CHECK (owner_id = auth.uid());
CREATE POLICY "Users can update own chats" ON chats
    USING (owner_id = auth.uid());
CREATE POLICY "Users can delete own chats" ON chats
    USING (owner_id = auth.uid());

-- Messages RLS
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can view own messages" ON messages
    USING (EXISTS (
        SELECT 1 FROM chats WHERE id = chat_id AND owner_id = auth.uid()
    ));
CREATE POLICY "Users can insert own messages" ON messages
    WITH CHECK (EXISTS (
        SELECT 1 FROM chats WHERE id = chat_id AND owner_id = auth.uid()
    ));

-- User settings RLS
ALTER TABLE user_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can view own settings" ON user_settings
    USING (auth.uid() = user_id);
CREATE POLICY "Users can upsert own settings" ON user_settings
    WITH CHECK (auth.uid() = user_id);